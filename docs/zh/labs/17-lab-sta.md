---
title: 实验二：看时序、修违例
description: 用 OpenSTA 读实验一的网表，把 arrival、required 与 slack 对回时序图，再压到 1 ns 制造违例并动手修掉。
---

# 实验二：看时序、修违例

实验一结束时你手上有一份网表和一块版图，但没有任何数字说明它“能跑多快”。这个实验补上这一课：用 OpenSTA（开源静态时序分析器）做门级静态时序分析（static timing analysis，STA），把报告里每一行对回时序路径图上的量，然后故意制造一个违例，再亲手把它修掉。

<figure markdown>
  ![时序路径](../assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">报告里的 Startpoint 与 Endpoint 就是图上的 FF1 与 FF2；arrival、required、slack 三个量都标在图上。</figcaption>
</figure>

## 一、前置条件

实验二的输入是实验一的产物。回到那个目录确认一下：

```bash
cd ~/eda/labs/and_or
ls netlist.v constraints.sdc   # 期望：两个文件都在
# 如果实验一还跑过 ORFS，可能还有寄生参数文件；没有也不影响，见下
find . -name '*.spef' -o -name '*.sdf' | head
```

**没有实验一的产物怎么办？** 门级 STA 只需要三样东西：门级网表、Liberty（单元时序与功耗库）、SDC 约束。网表用一条 Yosys 命令就能重新生成（见实验一第 3 步），因此下面这份脚本在任何时候都能独立运行。唯一的差别是**没有 SPEF（standard parasitic exchange format，寄生 RC 文件）时线延迟按 0 计算**，结果偏乐观——真实芯片里线上要花掉相当一部分延迟。

## 二、约束文件

先补全约束。实验一那份 SDC 只有时钟，这里加上输入输出延迟，否则从 `a`/`b`/`c`/`d` 出发的路径根本没有“起点时间”，工具不会给它们做建立时间检查：

```tcl
# constraints.sdc
create_clock -name clk -period 10 [get_ports clk]
set_input_delay  1.0 -clock clk [get_ports {a b c d}]
set_output_delay 1.0 -clock clk [get_ports q]
```

## 三、STA 脚本

```tcl
# sta.tcl —— 门级静态时序分析
set REF "$::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd"
read_liberty "$REF/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"   ;# 慢角（slow corner）用 ss_ 开头的库
read_verilog netlist.v
link_design and_or                    ;# 先建好设计，get_ports 才找得到端口
read_sdc constraints.sdc
# read_spef and_or.spef               ;# 有寄生参数就取消注释，线延迟才不是 0

report_checks -path_delay max -digits 3    ;# 建立时间（setup）：最差的一条
report_checks -path_delay min -digits 3    ;# 保持时间（hold）：最短的一条
report_wns                                  ;# 最差 slack
report_tns                                  ;# 所有违例路径 slack 之和
report_check_types -violators               ;# 扇出、转换时间、电容等设计规则违例
```

运行：

```bash
sta -no_init -exit sta.tcl
# 期望：先打印一段以 Startpoint / Endpoint / Path Group 开头的路径报告，
#       然后是 wns 与 tns 的数值行，最后是设计规则检查（没有违例时为空）
# 若 report_checks 输出 No paths found，说明 SDC 里没有 set_input_delay（见上一节）
```

## 四、把报告读成图上的量

一条路径报告的结构如下（数值为示例，随库、工具版本与工艺角变化）：

```text
Startpoint: a (input port clocked by clk)
Endpoint: q (rising edge-triggered flip-flop clocked by clk)
Path Group: clk
Path Type: max

  Delay    Time   Description
---------------------------------------------------------
   0.00    0.00   clock clk (rise edge)
   1.00    1.00   input external delay
   0.00    1.00 v a (in)
   0.02    1.02 v _0_/A (sky130_fd_sc_hd__nand2_1)
   0.05    1.07 v _0_/Y (sky130_fd_sc_hd__nand2_1)
   0.03    1.10 v _1_/Y (sky130_fd_sc_hd__nand2_1)
   0.03    1.13 v _2_/Y (sky130_fd_sc_hd__nand2_1)
   0.00    1.13 v q/D (sky130_fd_sc_hd__dfxtp_1)
           1.13   data arrival time

  10.00   10.00   clock clk (rise edge)
   0.00   10.00   clock network delay (ideal)
  -0.04    9.96   library setup time
           9.96   data required time
---------------------------------------------------------
           9.96   data required time
          -1.13   data arrival time
---------------------------------------------------------
           8.83   slack (MET)
```

对照 `fig-sta-path.svg`，四个量一一对应：

- `Startpoint` 是图上左边的 FF1（这里是输入端口 `a`），`Endpoint` 是右边的 FF2，`Path Group` 说明这条路径属于哪个时钟域；
- $\text{data arrival time} = T_{\text{clk2q}} + T_{\text{logic}}$，即数据从起点走到终点花了多久；
- $\text{data required time} = T_{\text{period}} + T_{\text{skew}} - T_{\text{setup}}$，即数据最晚必须在什么时候到；
- $\text{slack} = \text{required} - \text{arrival}$，非负即满足，括号里会写 `MET` 或 `VIOLATED`。

<figure markdown>
  ![setup 与 hold](../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">报告里的 library setup time 与 library hold time 就是波形上那两个红色、蓝色窗口的宽度。</figcaption>
</figure>

`report_checks -path_delay min` 的报告结构相同，但检查的是数据“来得太早”：数据必须在时钟沿之后的 hold 窗口结束之后才能变化。

## 五、制造一个违例

把周期从 10 ns 压到 1 ns，等于要求数据在 1 ns 内走完刚才 1.13 ns 才走完的路：

```bash
# 把 constraints.sdc 里的 -period 10 改成 1 后重跑
sed -i 's/-period [0-9.]*/-period 1/' constraints.sdc
sta -no_init -exit sta.tcl
# 期望：同一条路径的 slack 变成负数，形如 slack (VIOLATED) -0.x；
#       wns 打印同一个负数，tns 也是负数（只有一条违例路径时两者相等）
```

注意 `tns`（total negative slack）在只有一条违例路径时就等于 `wns`（worst negative slack）；路径多起来之后，tns 衡量的是“总共要补多少时间”，更能反映修复工作量。

| 报告字段 | 图上的含义 | 修复手段 |
| --- | --- | --- |
| `Startpoint` / `Endpoint` | 图上的 launch FF 与 capture FF | 先确认这条路径是不是你真想约束的，排除伪路径 |
| `data arrival time` | $T_{\text{clk2q}} + T_{\text{logic}}$ | 减少组合级数（流水线）、换驱动更强的单元、缩短线长 |
| `data required time` | $T_{\text{period}} + T_{\text{skew}} - T_{\text{setup}}$ | 放长周期（降频）、减小 clock skew、选 setup 更小的单元 |
| `library setup time` | 图上红色窗口 $T_{\text{setup}}$ | 换 setup 时间更小的单元（通常面积更大） |
| `library hold time` | 图上蓝色窗口 $T_{\text{hold}}$ | 加延迟单元或 buffer，把数据推晚一点 |
| `slack (VIOLATED)` | $\text{required} - \text{arrival} < 0$ | 先看约束是否真实，再决定改频率还是改设计 |

## 六、三种修法

**修法一：降频。** 最便宜也最容易被忽略——如果需求本来就是 20 MHz，那么 1 ns 的约束是错的，不是设计错了：

```bash
sed -i 's/-period [0-9.]*/-period 50/' constraints.sdc   # 20 MHz
sta -no_init -exit sta.tcl
# 期望：同一条路径 slack 重新为正（周期越长，required 越大）
```

**修法二：插入寄存器（流水线）。** 把一段组合逻辑切成两段，每段各自打一拍，代价是多一个周期的延迟：

```verilog
// and_or_pipe.v —— 两级流水：第一级各自算乘积项，第二级只做或
module and_or_pipe (
    input  wire a, b, c, d, clk,
    output reg  q
);
    reg t1_r, t2_r;
    always @(posedge clk) begin
        t1_r <= a & b;          // 第一级：一个与门 + 触发器
        t2_r <= ~c & d;         //        一个与门（含反相）+ 触发器
        q    <= t1_r | t2_r;    // 第二级：一个或门 + 触发器
    end
endmodule
```

改完之后每级只有一到两个门，$T_{\text{logic}}$ 大幅下降；代价是 `q` 相对输入晚两个时钟周期，功能上必须确认这个延迟可以接受。

**修法三：换驱动更强的单元 / 插 buffer。** 当瓶颈是线延迟或扇出过大时，换单元比改架构划算。这类操作要回到 OpenROAD（`sta` 只读不改）：

```tcl
# 在 OpenROAD 的 lab.tcl 里，placement 之后、CTS 之前插入
set_max_fanout 4 [current_design]
set_max_transition 0.3 [current_design]
estimate_parasitics -placement     ;# repair 需要寄生参数估计
repair_design                      ;# 自动插 buffer、换更强驱动
repair_timing -setup -setup_margin 0.2
```

## 七、hold 违例为什么要单独说

setup 违例和频率有关，hold 违例和频率**无关**：数据来得太早，跟时钟跑多快没关系，所以**降频修不好 hold**。它出现在工艺的“快角”（fast corner，晶体管快、延迟小，数据更容易冲过头），因此要用 `ff_` 开头的库来检查：

```bash
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/ | grep -E '__(tt|ff|ss)_'
# 期望：看到 tt / ff / ss 三类库，名字随 open_pdks 版本略有不同
# 把 sta.tcl 里的 read_liberty 换成 ff_ 那个库，再看 hold 报告
sta -no_init -exit sta.tcl
# 期望：Path Type 为 min 的报告里，data required time 由 hold 决定
```

修 hold 的手段是把数据推晚：插延迟单元（delay cell）或 buffer。

```tcl
# OpenROAD 里修 hold 的示意写法（参数随版本，先看 help repair_timing）
repair_timing -hold -hold_margin 0.1
```

## 八、一次看三个周期

把周期参数化，就能一眼看出 WNS 随频率的变化：

```tcl
# run.tcl —— 周期从环境变量读，其余与 sta.tcl 相同
set REF "$::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd"
read_liberty "$REF/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
read_verilog netlist.v
link_design and_or
create_clock -name clk -period $::env(PERIOD) [get_ports clk]
set_input_delay  1.0 -clock clk [get_ports {a b c d}]
set_output_delay 1.0 -clock clk [get_ports q]
report_wns
```

```bash
. ~/eda/env.sh          # 确保 PDK_ROOT 在环境里（run.tcl 用它拼库路径）
for T in 1 2 10; do
  printf 'period %-3s -> ' "${T}ns"
  PERIOD=$T sta -no_init -exit run.tcl | grep -i wns | head -1
done
# 期望：三行输出，周期越小 WNS 越小；1 ns 那行是负数。
# 具体数值随工具版本、库版本与是否有 SPEF 变化，别拿本书的数字当基准
```

!!! tip "slack 为负不等于芯片坏了"
    负 slack 只说明“在给定的约束下没满足”。真实项目里最常见的三种情况是：约束写错了（周期填成了 1 ns）、路径其实是伪路径（跨时钟域、静态配置寄存器）、以及确实需要改设计。所以顺序永远是：**先确认 SDC，再看关键路径，最后改设计**。反过来先改设计，往往是在优化一条根本不需要优化的路径。

## 下一步

时序报告的任何字段看不懂，去 [概念手册](../concepts/01-design.md) 查定义（slack、CPPR、Tsetup/Thold 都在里面）。想把理论补扎实，读 [3.3 时钟树与时序分析](../backend/cts-sta/01-clock.md)，那一章讲清了 skew 从哪来、CTS 为什么能改善 setup。

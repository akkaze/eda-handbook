---
title: 实验一：4 行 RTL 跑到 GDS
description: 写四行 RTL，用 iverilog 仿真、Yosys 综合到 sky130、OpenROAD 布局布线，导出 GDS 并用 KLayout 核对版图。
---

# 实验一：4 行 RTL 跑到 GDS

这是全书第一个完整实验。目标很小也很硬：把那个四行的 `and_or` 从 RTL（register transfer level，寄存器传输级）一路做到 GDSII（版图几何交换格式），每一步都留下一个能在文件系统里看见的产物。做完之后你会拥有一份自己机器上生成的网表、DEF（design exchange format，布局布线后的物理数据库）与版图，实验二会接着用它们做时序分析。

<figure markdown>
  ![RTL 到网表](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">这次实验走的就是图里这条线：四行 RTL 变成五个标准单元，再变成一块矩形版图。</figcaption>
</figure>

## 检查点表

| 步骤 | 命令 | 期望产物 |
| --- | --- | --- |
| 1 建工程 | `mkdir -p ~/eda/labs/and_or` | `and_or.v`、`tb_and_or.v` |
| 2 仿真 | `iverilog` + `vvp sim.out` | `sim.out`、`and_or.vcd` |
| 3 综合 | `yosys -p “...”` | `netlist.v`（5 个单元） |
| 4 布局布线 | `openroad lab.tcl` | `and_or.def`、`and_or.db`、`drc.rpt` |
| 5 出图 | `write_gds` + KLayout | `and_or.gds` |

整条链大约十几秒到一分钟，取决于机器。**每一步都别跳过**：跳过仿真，你会在版图上看到一个连错线的电路；跳过 `dfflibmap`，你会在 `link_design` 那里卡住。

## 步骤 1：建目录，写两个文件

```bash
mkdir -p ~/eda/labs/and_or && cd ~/eda/labs/and_or
. ~/eda/env.sh      # 按 5.1 建的环境文件；没有就手动 source oss-cad-suite/environment
pwd                 # 期望：/home/<你>/eda/labs/and_or
```

设计文件（全书共用，照抄即可）：

```verilog
// and_or.v
module and_or (
    input  wire a, b, c, d, clk,
    output reg  q
);
    wire y = (a & b) | (~c & d);
    always @(posedge clk) q <= y;
endmodule
```

测试平台：把 16 种输入组合依次加上去，每个组合停留一个时钟周期。

```verilog
// tb_and_or.v
`timescale 1ns / 1ps

module tb_and_or;
    reg  a, b, c, d, clk;
    wire q;
    integer i;

    and_or dut (.a(a), .b(b), .c(c), .d(d), .clk(clk), .q(q));

    initial begin
        $dumpfile("and_or.vcd");      // 波形文件，事后可以用 gtkwave 打开
        $dumpvars(0, tb_and_or);
    end

    initial clk = 0;
    always #5 clk = ~clk;             // 10 ns 周期

    initial begin
        $monitor("t=%0t  a b c d = %b%b%b%b  y = %b  q = %b",
                 $time, a, b, c, d, dut.y, q);
        for (i = 0; i < 16; i = i + 1) begin
            {a, b, c, d} = i[3:0];
            #10;                      // 每个组合等一个完整周期
        end
        $finish;
    end
endmodule
```

## 步骤 2：仿真，先确认逻辑对

```bash
iverilog -o sim.out and_or.v tb_and_or.v
# 期望：没有任何输出。有输出一般是语法错误或模块名拼错

vvp sim.out
# 期望：十几行 $monitor 打印，形如（数值是示例，具体时刻取决于你的时钟）
#   t=0    a b c d = 0000  y = 0  q = x
#   t=10   a b c d = 0001  y = 1  q = 0
#   ...
#   t=150  a b c d = 1111  y = 1  q = 1
# 关键观察两点：y 是组合输出，输入一变它立刻变；
#               q 只在 clk 上升沿更新，所以总比 y 慢半拍
```

想看波形就 `gtkwave and_or.vcd`（WSL 下需要 WSLg 或 X server）。仿真是最便宜的一步，后面所有工具都只保证“和这段 RTL 等价”，不保证“和你想的一样”。

## 步骤 3：Yosys 综合到 sky130

综合要做两件容易混淆的事：先用通用单元搭出逻辑（`synth`），再把通用单元映射到工艺库里的真实单元（`dfflibmap` + `abc`）。**很多人漏掉 `dfflibmap`，结果网表里留着 `$_DFF_P_`，后端工具不认识它。**

```bash
export LIB=$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
ls $LIB     # 期望：打印这个 .lib 的完整路径；报 No such file 说明 PDK_ROOT 指错了

yosys -p "
  read_liberty -lib $LIB;
  read_verilog and_or.v;
  synth -top and_or;
  dfflibmap -liberty $LIB;
  abc -liberty $LIB;
  clean;
  stat;
  write_verilog -noattr netlist.v
"
# 期望：stat 打印的 cells 一共 5 个，形如
#   sky130_fd_sc_hd__nand2_1   3
#   sky130_fd_sc_hd__inv_1     1
#   sky130_fd_sc_hd__dfxtp_1   1
# 具体的门类型可能随库版本与 abc 的划分略有不同（例如被划成复合门），总数在 5 上下就对了
```

三个参数值得说明：`read_liberty -lib` 让 Yosys 知道库里有哪些单元；`dfflibmap` 负责把触发器映射成 `dfxtp`（带 clock 的正沿 D 触发器）；`abc -liberty` 负责组合逻辑的工艺映射。`write_verilog -noattr` 去掉属性行，网表更干净，后端读起来也更稳。

## 步骤 4：OpenROAD 布局布线

先写一个最简单的时序约束（SDC 文件，Synopsys design constraints），只有时钟：

```tcl
# constraints.sdc
create_clock -name clk -period 10 [get_ports clk]
```

再写 OpenROAD 脚本。下面这份是“最小可执行骨架”，每一行都对应后端流程里的一个阶段：

```tcl
# lab.tcl —— 从门级网表到 GDS 的最小 OpenROAD 脚本
set REF "$::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd"
set LIB "$REF/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"

read_lef $REF/lef/sky130_fd_sc_hd__nom.tlef    ;# 工艺 LEF：层、via、布线规则
read_lef $REF/lef/sky130_fd_sc_hd.lef          ;# 单元 LEF：每个单元的外形与引脚位置
read_liberty $LIB                              ;# 时序与功耗模型
read_verilog netlist.v
link_design and_or                             ;# 把网表实例与 LEF/Liberty 里的单元对上

initialize_floorplan -utilization 30 -aspect_ratio 1 -core_space 2 -site unithd
make_tracks -x_pitch 0.46 -y_pitch 0.34 -x_offset 0.23 -y_offset 0.17
place_pins -hor_layers met3 -ver_layers met2
read_sdc constraints.sdc                       ;# 没有时钟定义，后面的 CTS 无事可做

global_placement -density 0.4                  ;# 解析式全局布局
detailed_placement                             ;# 对齐到行与站点，消除重叠
set_wire_rc -signal -layer met2                ;# 给时序估算一个 RC 量级
set_wire_rc -clock  -layer met3
clock_tree_synthesis -buf_list {sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_8} \
                     -root_buf sky130_fd_sc_hd__clkbuf_8
global_route                                   ;# 先决定大致走哪层、哪条通道
detailed_route -output_drc drc.rpt \
               -bottom_routing_layer met1 -top_routing_layer met5

write_def and_or.def                           ;# 布局与布线的文本记录
write_db  and_or.db                            ;# OpenROAD 自己的数据库，便于二次打开
write_gds and_or.gds                           ;# 版图
puts "DONE: and_or.def / and_or.db / and_or.gds"
```

运行：

```bash
openroad lab.tcl
# 期望：日志依次出现 floorplan、placement、CTS、global route、detailed route 的段落，
#       最后一行是 DONE: and_or.def / and_or.db / and_or.gds
# 若 detailed_route 报 unroute 或 DRC，先确认 place_pins 有没有真的把引脚放出来
```

`make_tracks` 的两个 pitch 与 offset 来自 PDK 的 tech LEF（sky130 里 met1 是 0.34/0.17，met2 是 0.46/0.23）；手抄容易与 PDK 版本不一致，最省事的办法是抄 ORFS 对应 platform 的 `make_tracks` 脚本。

不想手写这些 Tcl（工具内嵌的脚本语言）？ORFS 已经把整条链封装成了 `make`：

```bash
# 先准备 designs/sky130hd/and_or/{config.mk,constraint.sdc} 与 designs/src/and_or/and_or.v
# config.mk 的关键几行：DESIGN_NAME / PLATFORM=sky130hd / VERILOG_FILES / SDC_FILE，其余有默认值
cd ~/eda/designs/OpenROAD-flow-scripts
make DESIGN_CONFIG=./designs/sky130hd/and_or/config.mk
# 期望：跑完 synth/floorplan/place/cts/route/finish 各阶段，结果在 ./results/sky130hd/and_or/base/
```

## 步骤 5：打开版图

```bash
klayout and_or.gds
# 期望：KLayout 打开一个很小的版图，能看到 die 边界与若干标准单元行
# 层可见性：met1 / met2 / via 这些布线层就在文件里，勾上就能看到连线；
# 若整屏空白，几乎一定是层没勾选，或打开的是空文件
```

有一点必须说清楚：`write_gds` 写出的是**这个设计自己的几何**（布线金属、via、单元实例的放置）。`nwell`、`poly`、`diff` 这些器件层属于标准单元（standard cell，工艺库里预先设计好的等高逻辑单元）自己的 GDS，要看到它们必须把 `sky130_fd_sc_hd` 的单元 GDS 合并进来——ORFS 的 `make gds`（用开源版图工具 KLayout 做合并）就是干这件事的。

```bash
# ORFS 路线：先合并标准单元 GDS，再打开
cd ~/eda/designs/OpenROAD-flow-scripts
make gds DESIGN_CONFIG=./designs/sky130hd/and_or/config.mk
make gui_final DESIGN_CONFIG=./designs/sky130hd/and_or/config.mk
# 期望：gui_final 直接在 KLayout 里打开合并后的版图，能看到完整的单元内部层次
```

## 步骤 6：核对检查点

```bash
# 1) 网表里应该正好 5 个单元实例
grep -cE '^\s+sky130_fd_sc_hd__' netlist.v      # 期望：5
# 2) DEF 里应该有 COMPONENTS 段（每个单元一个实例）
grep -n '^COMPONENTS' and_or.def                # 期望：打印 COMPONENTS 行与条数
grep -c '^ *- ' and_or.def                      # 期望：与单元数同量级
# 3) 文件都在，大小不为 0
ls -lh netlist.v and_or.def and_or.db and_or.gds
# 期望：四个文件都存在；.gds 通常只有几 KB 到几十 KB，这是正常的——电路只有 5 个单元
```

如果网表里数是 0，说明综合时 `synth` 没有把模块展平，检查 `synth -top and_or` 的顶层名是否与模块名一致；如果 DEF 里没有 `COMPONENTS`，说明 `link_design` 或 `place_pins` 之前就失败了。

## 故障排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `Error: cannot open liberty file` | `$LIB` 路径拼错、`PDK_ROOT` 未导出 | `echo $PDK_ROOT` 与 `ls $LIB` 双向确认，注意 `sky130A` 这一层 |
| `link_design` 报 undefined module `$_DFF_P_` | 综合时漏了 `dfflibmap` | 在 `abc` 之前补 `dfflibmap -liberty $LIB`，重跑综合 |
| `link_design` 报 undefined module `and_or` | 网表里的顶层名不对（默认用文件里的第一个模块） | 检查 `yosys` 里的 `-top and_or`，或看 `netlist.v` 里的 module 名 |
| `detailed_route` 报未布通的 net | 引脚没放出来，或布线层范围选错 | 确认 `place_pins` 执行成功、`-bottom/-top_routing_layer` 在 PDK 允许的范围内 |
| KLayout 打开一片空白 | 层没勾选，或打开的是空 GDS | 打开 Layers 面板勾选 met1/met2；确认 `and_or.gds` 大小不为 0 |
| CTS（clock tree synthesis，时钟树综合）什么都没做 | 没读 SDC，没有时钟定义 | 在 `clock_tree_synthesis` 之前 `read_sdc constraints.sdc` |

!!! tip "把每一步的产物都留着"
    这个实验最值钱的不是最后的 GDS，而是中间那些文件：`netlist.v` 是综合的结果，`and_or.def` 是布局布线的记录，`drc.rpt` 是布线的体检报告。实验二会直接拿 `netlist.v` 去做时序分析，如果现在把它们删了，就得从头再跑一遍。建议每个实验目录配一份 `README` 记下工具版本（`yosys -V`、`openroad -version`），半年后回看时你会感谢自己。

## 下一步

网表和版图都有了，但它们对不对？去 [5.3 实验二：看时序、修违例](17-lab-sta.md) 用 OpenSTA 读同一份网表，把 slack 算出来，再故意制造一个违例并把它修掉。

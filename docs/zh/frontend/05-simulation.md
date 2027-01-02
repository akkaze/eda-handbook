---
title: 仿真与验证
description: 仿真与综合读同一份代码却语义不同；本节用 iverilog 与 Verilator 跑通 testbench，说明仿真为何证明不了正确。
---

# 仿真与验证

本节解决「写的 RTL 到底动没动对」这个问题。读完你应该能从零写出一份时钟、复位、激励、打印都齐的 testbench（测试平台），用 iverilog 与 Verilator 各跑一遍，并且明白为什么跑通仿真只是必要条件、不是充分条件。

## 同一份代码，两种语义

综合器把 `always` 块理解成硬件：`posedge clk` 是触发器，`if` 是 mux，整个模块同时存在。仿真器把它理解成软件：有一个事件队列，按时间先后执行语句，`#10` 真的会等 10 个时间单位。

两套语义的交集就是可综合子集。这也解释了为什么「仿真通过」不能保证综合通过——你写的 `$display`、`initial`、`#delay` 在仿真器里都有明确语义，在综合器眼里只是需要忽略的东西。反过来说，综合器报的 latch 警告在仿真里完全看不出来，因为仿真器不需要为「保持」造一个元件。

<figure markdown>
  ![同一份代码，两种语义](../assets/figures/sim/sim-02-two-semantics.webp)
  <figcaption markdown="1">同一行 `always @(posedge clk) if (sel) q <= d;`：左边被读成触发器加一个 mux，右边被读成事件队列里按时间顺序执行的一句赋值。</figcaption>
</figure>

## testbench 的骨架

testbench 不是硬件，它是一段纯软件：产生时钟、施加激励、观察输出、写波形。五个组成部分缺一不可：

1. **时钟**：`always #5 clk = ~clk;` 给出 10 ns 周期；
2. **复位**：先拉低再释放，给寄存器一个确定的起点（`and_or` 没有复位端，所以这一步在它身上省略）；
3. **激励**：在时钟沿**之后**改输入，避免与采样竞争；
4. **观察与打印**：`$display` 打出时刻与关键信号，供自动化判断 PASS / FAIL；
5. **收尾**：`$dumpfile` / `$dumpvars` 写波形，`$finish` 结束仿真，否则 `vvp` 会一直跑到天荒地老。

<figure markdown>
  ![testbench 的五个组成部分](../assets/figures/sim/sim-01-testbench-parts.webp)
  <figcaption markdown="1">时钟、复位、激励、观察打印、收尾：五部分各有各的职责，缺一环就得到一份「跑完了但什么也没说」的日志。</figcaption>
</figure>

```verilog
`timescale 1ns / 1ps
module tb_and_or;
    reg  a, b, c, d, clk;
    wire q;

    and_or dut (.a(a), .b(b), .c(c), .d(d), .clk(clk), .q(q));

    initial clk = 1'b0;
    always #5 clk = ~clk;               // 周期 10 ns

    integer errors = 0;

    // 每个上升沿打印一次：y 是组合结果，q 是沿前的旧值
    always @(posedge clk)
        $display("t=%0t a=%b b=%b c=%b d=%b y=%b q=%b", $time, a, b, c, d, dut.y, q);

    // 最小的记分板：只有"期望值 vs 实际值"这一步
    task automatic check(input expected);
        if (dut.y !== expected) begin
            errors = errors + 1;
            $display("FAIL t=%0t y=%b expected %b", $time, dut.y, expected);
        end
    endtask

    initial begin
        $dumpfile("dump.vcd");          // 波形文件名
        $dumpvars(0, tb_and_or);        // 0 = 递归 dump 所有层次
        {a, b, c, d} = 4'b0000;

        @(negedge clk); a = 1; b = 1; c = 0; d = 0; #1 check(1'b1);  // a & b = 1
        @(negedge clk); a = 0; b = 1; c = 0; d = 0; #1 check(1'b0);  // 两项都为 0
        @(negedge clk); a = 0; b = 0; c = 1; d = 1; #1 check(1'b0);  // ~c = 0
        @(negedge clk); a = 1; b = 1; c = 1; d = 1; #1 check(1'b1);  // 仍是 a & b = 1
        @(negedge clk) begin
            if (errors == 0) $display("PASS");
            else             $display("FAIL: %0d error(s)", errors);
        end
        $finish;                        // 不写这句，vvp 会一直跑
    end
endmodule

```

## 跑起来
```bash
# 编译并运行：iverilog 负责编译，vvp 是它的运行时
iverilog -g2012 -o sim.out tb_and_or.v and_or.v && vvp sim.out
# 期望看到 5 行 "t=... y=... q=..."，最后一行是 "PASS"；出现 FAIL 行说明功能错了

# 看波形：gtkwave 是 GUI 程序，需要图形环境
# WSL 下要装 X server（或 WSLg），否则把 dump.vcd 拷到 Windows 侧打开
gtkwave dump.vcd

# 只做静态检查，不仿真：不产生波形、不跑激励，只挑可疑写法
verilator --lint-only -Wall and_or.v
# 期望 0 warning；出现 WIDTH 基本就是位宽不匹配，出现 LATCH 就是上一节的事

```

lint 与仿真的差别值得说清：lint 在**编译期**看代码形状（位宽、未驱动、未使用、组合环），不需要你写激励，也不关心功能是否正确。它是性价比最高的检查，应该挂在每次提交上。仿真在**运行期**看取值，能验证功能，但只验证你给了激励的那部分。

## Verilator 的编译型仿真

Verilator 不做解释执行，它把你的 Verilog 翻译成 C++，再用 g++ 编成一个可执行文件。流程是：Verilog → C++ 模型 → 可执行文件 → 运行时打印波形。好处是快一到两个数量级，代价是每次改代码都要重新编译，而且对「非可综合」语法的支持要显式打开。
```bash
# --binary 让 Verilator 自己生成并编译 C++ harness（需要 5.0 及以上）
# --timing 打开 #delay 与 initial 块支持，否则 testbench 里的 #5 不生效
# --trace  才有 $dumpvars 的波形，否则会提示 "$dumpvar ignored"
verilator --binary --timing --trace -j 0 -Wall tb_and_or.v and_or.v -o sim_veri
./obj_dir/sim_veri
# 期望输出与 vvp 版一致的 PASS / FAIL 结论，但快得多；波形在 dump.vcd

```

大型项目里不会把 testbench 写成 Verilog，而是用 C++ 写 harness（外壳程序：每个周期调一次求值、直接读写被测设计的端口）：`#include "Vand_or.h"`，每个周期 `dut->eval()`，直接读写 `dut->a`、`dut->q`。这就是 UVM 之外的另一条路，也是开源 CPU 项目（如香山、Vortex）的主力验证方式。

## 验证方法学简表

四种做法各管一段，谁也替代不了谁：

<figure markdown>
  ![验证方法学简表](../assets/figures/sim/sim-03-verify-methods.webp)
  <figcaption markdown="1">四种做法各自能发现什么、又漏掉什么；覆盖率只统计发生过什么，判断对错要靠记分板或断言。</figcaption>
</figure>

| 方法 | 做法 | 能发现 | 漏掉 |
| --- | --- | --- | --- |
| 定向测试 | 手写激励覆盖典型场景 | 你想到的场景里的功能错误 | 你没想到的组合 |
| 随机激励 + 记分板 | 随机输入，参考模型算期望值并与 DUT（device under test，被测设计）比对 | 深组合、边界情况、状态机死角 | 参考模型自身写错；没随到的区域 |
| 断言（SVA） | 把设计意图写成时序性质，运行中持续检查 | 违反协议与时序约定的**那一刻** | 没写进断言的意图 |
| 覆盖率 | 行覆盖、翻转覆盖、功能覆盖统计 | 你还没测到的地方 | 覆盖率 100% 也不等于正确 |

覆盖率的价值在于**证伪「我测够了」**：如果 `c` 这个输入从来没翻转过，你就有理由怀疑自己的激励。但它只统计「发生过什么」，不判断「对不对」，所以必须和记分板或断言配合。

## 断言：把意图写成可检查的性质
```verilog
// 每个上升沿，q 都应等于上一个沿采样到的 y —— 这就是 and_or 的全部功能
ap_q_follows_y: assert property (@(posedge clk) q == $past(y));
// 失败时工具打印 "Assertion failed"，并给出时刻与所在文件行号

```

`assert property` 需要仿真器或形式工具支持：Icarus 与 Verilator 都只实现了 SVA 的一个子集，商用仿真器最完整，SymbiYosys 则能把它当成数学命题来证明。如果你的工具版本报语法错误，把这段当作文档读，不影响后面的理解。

!!! tip "激励要远离采样点"
    上面的 testbench 在 `negedge clk` 改输入，就是为了避开上升沿的竞争。如果激励也在 `posedge clk` 用阻塞赋值改，仿真器按事件队列的任意顺序执行，你会得到「同一份代码换一个仿真器结果就变」的经典事故。这也是 `$past` 相关断言最常见的假失败来源。

## 仿真为什么证明不了正确

设输入有 $n$ 位、内部状态有 $m$ 位，需要检查的取值组合是 $2^{n+m}$ 量级；而一次仿真只走过一条路径。

$$\frac{\#\,\text{sequences actually run}}{2^{\,n+m}} \approx 0$$

三个具体原因：**采样有限**，你只跑了自己给的几百个周期；**激励偏差**，随机激励的分布仍然是你选的概率分布，边界值往往落不进去；**结论方向**，仿真只能给出「未发现错误」，不能给出「没有错误」。

<figure markdown>
  ![仿真为什么证明不了正确](../assets/figures/sim/sim-04-why-sim-cannot-prove.webp)
  <figcaption markdown="1">$2^{n+m}$ 种组合里只走过一条路径，所以结论只能是「未发现错误」。</figcaption>
</figure>

想得到后者，必须换一种方法——用数学证明两个电路在所有输入下行为一致。

<figure markdown>
  ![仿真的两种对象](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">同一张网表，两种仿真对象。</figcaption>
</figure>

- 左边是 RTL 仿真：iverilog / Verilator 直接读 `.v`。
- 右边门级仿真必须额外提供标准单元的行为模型（`sky130_fd_sc_hd` 的 `.v` 文件），否则仿真器根本不认识 `nand2_1`。

门级仿真的用途是确认「综合没改坏」以及「时序信息加进来之后对不对」，但它比 RTL 仿真慢一到两个数量级，跑不了长激励。工业界的做法是：RTL 仿真跑功能，形式等价检查证明综合前后一致，静态时序分析管时序——三者分工，不互相替代。

<figure markdown>
  ![时序仿真：把标准单元延迟放回网表](../assets/figures/netlist/netlist-03-timing-sim.webp)
  <figcaption markdown="1">门级网表本身不含延迟，时序仿真把每个单元的延迟按事件逐个累加，用波形看这次激励下的建立裕量。</figcaption>
</figure>

- 每次信号跳变都按 `INV_X1 0.08 ns`、`NAND2_X1 0.12 ns` 这样的延迟算出新时刻，插进事件队列。
- 波形上量到的传播延迟与下一个时钟沿的对齐关系，就是这次激励下的 slack。
- 它只覆盖「这一组激励」的时序，穷举所有路径是 STA 的活。

下一步：[2.4 形式验证与等价检查](07-formal.md) 会说明怎么用 SAT 把「没有错误」这句话变成可执行的证明。

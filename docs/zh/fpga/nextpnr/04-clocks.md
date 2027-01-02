---
title: "nextpnr：资源与时钟"
description: "四行 RTL 占多少资源、时钟资源为什么必须走 BUFG、nextpnr 的时钟树怎么搭，以及 MMCM 与多时钟域在工具里怎么落。"
---

# nextpnr：资源与时钟

这一页回到器件本身：这个电路占多少资源、时钟资源怎么插缓冲、时钟树与 MMCM 在工具里怎么搭。

## 这个电路占多少资源

iCE40 HX8K 有 7680 个逻辑单元、32 块 4 kbit BRAM，以及若干 PLL。本书这个 `and_or` 综合后只有两三个 LUT4 加一个触发器，利用率分母是 7680，所以日志里会显示接近 0%。

!!! tip "为什么它几乎不占资源"
    四行 RTL 只描述了一个 5 输入组合函数加一个触发器。5 个输入装不进一个 LUT4，所以至少要两级 LUT，但也就到此为止了；全器件 7680 个逻辑单元意味着这块芯片能装下数千个这样的模块。想知道“真的塞满”是什么样子，可以拿一个 RISC-V 软核的综合报告（比如 picorv32）对照着看资源表和时序报告。

## 时钟资源与自动插缓冲

上面说 FPGA 的时钟网络是预先造好的。这一节看它由哪些原语搭成，以及 nextpnr 在什么时候替你插缓冲——这些原语都是器件里已有的固有资源，工具只做「选择与放置」，不做「创造」。

<figure markdown>
  ![FPGA 缓冲器原语：BUFG / BUFR / BUFCE / IOB](../../assets/figures/fpga-clock/fpga-clock-01-primitives.webp)
  <figcaption markdown="1">四种原语的区别在覆盖范围与使能方式</figcaption>
</figure>

- BUFG 是全局时钟缓冲器，驱动整个器件、路径对称、偏斜最小，但数量有限；BUFR（regional clock buffer，区域时钟缓冲器）只覆盖所在 Bank 或相邻区域，比 BUFG 省资源；BUFCE 在缓冲器上加了使能端，可动态开关时钟、让下级触发器停止翻转；IOB 位于引脚边界，把内部逻辑接到器件引脚。

有了 BUFCE 这类原语，FPGA 上的「门控」就不该拿查找表搭：用 LUT 与门切时钟会引入不可预测的延迟与毛刺，还会把一条时钟变成大量局部时钟网络。

<figure markdown>
  ![在 FPGA 上怎么实现门控](../../assets/figures/fpga-clock/fpga-clock-02-gating-on-fpga.webp)
  <figcaption markdown="1">左边是不推荐的做法——用 LUT 做与门切时钟；右边是推荐做法——把 CE 接进 BUFGCE，再由它驱动下游触发器。</figcaption>
</figure>

- 中间三步是工具链的分工：综合阶段识别互斥的使能逻辑并插入时钟使能，布局布线阶段把 BUFGCE（带使能端的全局时钟缓冲器）放到全局时钟网络上，静态时序分析把 CE 端口当作时钟路径的一部分检查。
- 检查项：使能信号必须满足建立保持要求，同一时钟域尽量共用一个门控点，不要用普通信号驱动多个门控单元形成时钟树。

缓冲不只出现在时钟上。布线阶段 nextpnr 会自己插：

<figure markdown>
  ![nextpnr 中的自动缓冲器插入](../../assets/figures/fpga-clock/fpga-clock-03-auto-buffer-loop.webp)
  <figcaption markdown="1">时序驱动的布局布线主循环</figcaption>
</figure>

- 布局 → 布线 → 时序分析引擎评估建立/保持；达标则布线完成，未达标就进入自动缓冲器插入——识别关键路径，在长线或高扇出节点插入缓冲器，重新评估时序后进入下一轮。

- 右下角标注的 `--tmg-ripup` 会在需要时拆线重布，再次优化。

<figure markdown>
  !["自动"体现在哪些环节](../../assets/figures/fpga-clock/fpga-clock-04-automation-stages.webp)
  <figcaption markdown="1">三处自动行为</figcaption>
</figure>

- 打包阶段为顶层端口自动插入 I/O 缓冲器（可用 `--no-iobs` 或 `--out-of-context` 绕过）；布线阶段发现长距离走线或高扇出网络的延迟超标时，自动插入多级缓冲器；时钟处理阶段把时钟信号自动提升为 BUFG/BUFR，并为其安排布局。

- 三个环节都不需要用户手工例化缓冲器。

<figure markdown>
  ![自动插入与架构原语](../../assets/figures/fpga-clock/fpga-clock-05-select-not-create.webp)
  <figcaption markdown="1">工具只从已有原语库里挑，不新造缓冲器。</figcaption>
</figure>

- BUFG、BUFHCE（水平方向的时钟缓冲器）、BUFCE、IOB、BUFR 都是器件固有资源，数量固定。
- 工具做的事是按驱动范围选一个、放到物理上合适的位置，而不是在任意逻辑路径上加通用缓冲器。

所以读日志时不必去找「谁插了这个 buffer」：`--freq` 不达标之后冒出来的那些缓冲器是工具自己加的。想干预通常改约束或换器件，手工例化原语只留给特殊目的。

## 时钟树在工具里怎么搭

时钟不是普通网线，工具对它是单独一趟流水线。

<figure markdown>
  ![时钟树总体流程](../../assets/figures/fpga-clock/fpga-clock-10-clock-pipeline.webp)
  <figcaption markdown="1">五个步骤串起来</figcaption>
</figure>

- 先做扇出分析，再按阈值决定插不插缓冲器（下一张图展开），然后做资源检查（$\text{used\_bufg}<\text{available\_bufg}$），通过后由布线器把这些缓冲器引导到全局时钟网络（`RouteOptions::network=GlobalClock`），最后 STA（static timing analysis，静态时序分析）以 propagated 模式计算真实时钟延迟，而不是假设时钟瞬时到达。

<figure markdown>
  ![扇出分析：按时钟引脚计数](../../assets/figures/fpga-clock/fpga-clock-11-fanout-analysis.webp)
  <figcaption markdown="1">扇出不能按「连了几根网线」算，要按「接了几个时钟引脚」算：一个 8 位寄存器的时钟端贡献 8 个扇出，$\text{fanout}=1+8+1=10$。</figcaption>
</figure>

- 下面的表给出判定——`clk_a` 扇出 10，插；`clk_b` 扇出 3，不插；`clk_mmcm` 扇出只有 1，但目标是 MMCM 输入，仍然插（强制）。

<figure markdown>
  ![全局缓冲器资源约束检查](../../assets/figures/fpga-clock/fpga-clock-12-bufg-resource-check.webp)
  <figcaption markdown="1">决定要插之后还要看资源够不够</figcaption>
</figure>

- $\text{available\_bufg}=32$、$\text{used\_bufg}=4$ 时通过；想要第 33 个就越界，工具报 `NO_GLOBAL_BUFFER` 并给出警告。

- 注意它不会悄悄退回普通 fabric 布线——那等于把全局时钟降级成本地网络，偏斜与时序都会失控；出路只有减少时钟域或换更大的器件。

## MMCM 与时钟域

时钟还可能是 MMCM（mixed-mode clock manager，片上的时钟倍频与移相硬核）/PLL 产生的，这时路径比普通时钟多几段。

<figure markdown>
  ![MMCM/PLL 时钟路径全景](../../assets/figures/fpga-clock/fpga-clock-13-mmcm-path.webp)
  <figcaption markdown="1">输入侧</figcaption>
</figure>

- `clk_in` 先过 BUFG 再进 CLKIN；输出侧：CLKOUT0 与 CLKOUT1 各自过 BUFG 再上全局网络；反馈侧：CLKFBOUT 回到 CLKFBIN 的这段不插 BUFG，保持直连——反馈路径是用来对齐相位的，插缓冲器只会把相位估错。

- 下面的表把三条路径与「插什么」逐行对应。

<figure markdown>
  ![相关时钟与无关时钟](../../assets/figures/fpga-clock/fpga-clock-14-related-clocks.webp)
  <figcaption markdown="1">同一 MMCM 的输出相关，跨 MMCM 的输出无关。</figcaption>
</figure>

- 同一个 MMCM 的两个输出（如 83.33 MHz 与 166.67 MHz）频率不同但相位固定，属于相关时钟，跨域路径按 setup / hold 正常检查。
- 不同 MMCM 的输出之间没有固定相位关系，属于无关时钟：工具不能按统一时钟算，只能交给 CDC（clock domain crossing，跨时钟域）单独检查。

## 下一步

流程跑通了，但你可能还没装齐工具。下一篇 [5.1 环境搭建](../../labs/15-setup.md) 把 Yosys、nextpnr、OpenROAD、KLayout 一次装好，并给出一个自检脚本，让你确认自己机器上的版本与本书一致。

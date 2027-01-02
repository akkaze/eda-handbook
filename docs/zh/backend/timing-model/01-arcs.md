---
title: "时序模型：弧、表与路径"
description: "一条 cell arc 返回的六个数字从哪来、这些量级有多大、一条路径在电路上长什么样，以及从弧到最高频率的三步推导。"
---

# 时序模型：弧、表与路径

前面几章一直在用 slack，但 slack 里的每一个延迟都不是算出来的，而是**查出来的**。这一章补上那个缺口：时序图只说明谁连谁，要知道多慢，边上必须有权重，而权重来自时序模型（DelayModel）。

## 一条弧、一张表

一条 cell arc（单元时序弧，某个输入到某个输出之间的一条延迟关系）返回六个数字：rising 与 falling 各一组 max_delay、min_delay、slew（转换时间，边沿从低摆到高或从高摆到低所需的时间）。ASIC 侧这些数字来自 Liberty 的二维查找表——横轴是输入转换时间，纵轴是输出负载电容，交点处的延迟由厂家表征后填进去。

<figure markdown>
  ![Liberty 二维查表与双线性插值](../../assets/figures/sta/timing-model-01-liberty-lut.webp)
  <figcaption markdown="1">每一格对应一对（输入转换时间，输出负载）。</figcaption>
</figure>

- 查表即 $\text{delay}=LUT[\text{input\_slew}][\text{output\_load}]$（LUT 即 look-up table，延迟查找表：把厂家表征好的延迟按 slew 与 load 存成二维表，查表加插值代替公式）：一行一个 slew、一列一个 load。
- 落在格点之间时用双线性插值——沿一个方向插两次，再沿另一个方向插一次。

- 底注两点：输入转换越慢、负载越大，延迟越大；用一条线性公式代替这张表，会系统性地低估慢路径。

「查表出延迟」的前提是时序图里根本没有几何：物理引脚留在 OpenDB，时序分析只认库与寄生。

<figure markdown>
  ![时序图与物理引脚的剥离](../../assets/figures/sta/timing-model-08-graph-network.webp)
  <figcaption markdown="1">Vertex 与 Edge 不持有几何，物理细节留在 `Network` 适配器背后。</figcaption>
</figure>

- **物理世界（OpenDB）**：`dbITerm` 是实例引脚，下面挂 `dbMTerm` / `dbMPin` 的几何形状，时序图看不到它们。
- **`Network` 适配器**：用 `vertexIndex(Pin*)` 把物理引脚映射成顶点编号，再往上提供 `vertexIndex(Cell)` 与 `childIterator()`；换一种网表实现只要重写这个适配器。
- **时序图**：`Vertex` 只有「pin 指针 + `paths[]` + `slews[]`」，`Edge` 只有「from / to + `TimingArcSet`」，`TimingArc` 只有 `from_rf` / `to_rf` / `sense`——都不含坐标。
- **搜索与延迟**：前向 leveled BFS 传播到达时间；`findDelays` 按 `(scene, min/max)` 并行 BFS 查 Liberty / SPEF（standard parasitic exchange format，布线后提取出的寄生 RC 文本格式）；`deratedDelay` 再按 Tag 的 `dcalc_ap` 读 `arcDelay`。
- 所以延迟计算只查 Liberty 与 SPEF，不查物理几何——几何只在寄生提取阶段被压缩成 RC。

## 实测：这些数到底多大

<figure markdown>
  ![DelayModel 读取 Vivado 时序数据的实测结果](../../assets/figures/sta/timing-model-02-measured-values.webp)
  <figcaption markdown="1">某次 DelayModel</figcaption>
</figure>

- :Vivado 的实测值（器件 xc7a100tftg256-3）：LUT 的多数弧在 0.097 ns 附近，约四分之一落在 0.21–0.25 ns
- 触发器 clk→Q 在 0.313–0.393 ns、setup 0.027 ns
- MUXF7/MUXF8 走独立的弧
- 块 RAM 的 clk→out 约 1.846 ns。

- 数量级说明：门延迟是几百皮秒，块 RAM 与跨层互连是纳秒级。

## 一条路径在电路上长什么样

弧和表都是抽象说法，落到电路上就是两个寄存器，加中间那串门。

<figure markdown>
  ![一条时序路径：DFF → 两级逻辑 → DFF](../../assets/figures/fig-timing-path.svg)
  <figcaption markdown="1">起点 DFF 的 q 穿过两级 AND，进终点 DFF 的 d。</figcaption>
</figure>

- 三段延迟依次是 $t_{\text{clk}\rightarrow q}$、$t_1$、$t_2$，再叠上终点寄存器的 setup 时间，就是这条路径的周期下界。
- x1、x2 是别的扇入，不影响这条路径的延迟，但每多一级门就多一段 $t$——这正是 AOCV（advanced OCV，按逻辑深度与物理距离缩放悲观系数的片上变异模型）按逻辑深度打折的物理来源。

<figure markdown>
  ![时序在网表上逐事件传播：t0 输入跳变、t1 n1 翻转、t2 n2 翻转](../../assets/figures/sta/sta-02-event-propagation.webp)
  <figcaption markdown="1">逐事件推进：输入在 t0 跳变，按单元延迟依次算出 n1 在 t1 翻转、n2 在 t2 翻转，最后落到触发器的建立窗口里。</figcaption>
</figure>

- 每个节点的翻转时刻等于上游时刻加单元延迟，同一时刻的多个事件按时间先后出队。
- 这条链上累加出的 t2 就是数据到达时间，它与下一个时钟沿的距离决定 slack。
- STA 只是把这套累加搬到图上一次算完，不必真的跑激励。

## 从弧到频率：三步推导

有了每条弧的数，剩下的是一条固定的推导链：给每条边赋权 → 前向算到达时间 → 后向算要求时间 → 相减得 slack → 由 slack 反推周期与频率。

<figure markdown>
  ![从时序图到频率的五步推导](../../assets/figures/sta/timing-model-03-derivation.webp)
  <figcaption markdown="1">五步走完</figcaption>
</figure>

- 先建图并为 cell arc、net arc 赋权
- 再取一条路径做前向累加得到 arrival（图中 0.313 + 0.13 + 0.50 + … 一路加到 1.52 ns）
- 然后用时钟周期与 setup 约束算出 required
- 相减得 slack
- 最后 $T_{\min}=T_{\text{clk}}-\text{slack}$ 与 $f_{\max}=1/T_{\min}$ 把余量翻译成频率（约 1.92 GHz）。

<figure markdown>
  ![slack 与频率的几何关系](../../assets/figures/sta/timing-model-04-slack-geometry.webp)
  <figcaption markdown="1">把同一个周期画在时间轴上：数据必须在下一个时钟沿之前稳定，setup 那一小段把它再往前推，剩下没被用掉的那截就是 slack。</figcaption>
</figure>

- 周期缩短到 slack 被吃掉为止，就得到 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ 与 $f_{\max}=1/T_{\min}$——频率不是「算」出来的新量，而是 slack 的另一种写法。

## 下一步

模型建好之后还要问它对不对：漏掉一条路径，工具照样报满足，见 [3.8.2 模型失效与时钟模式](02-modes.md)。

---
title: 时序模型：延迟从哪来
description: 时序图只说明谁连谁，每个延迟数都是查出来的：一条弧六个数、Liberty 二维表与双线性插值、从弧到频率的推导链，以及模型错了会怎样。
---

# 时序模型：延迟从哪来

前面几章一直在用 slack，但 slack 里的每一个延迟都不是算出来的，而是**查出来的**。这一章补上那个缺口：时序图只说明谁连谁，要知道多慢，边上必须有权重，而权重来自时序模型（DelayModel）。

## 一条弧、一张表

一条 cell arc 返回六个数字：rising 与 falling 各一组 max_delay、min_delay、slew。ASIC 侧这些数字来自 Liberty 的二维查找表——横轴是输入转换时间，纵轴是输出负载电容，交点处的延迟由厂家表征后填进去。

<figure markdown>
  ![Liberty 二维查表与双线性插值](../assets/figures/sta/timing-model-01-liberty-lut.webp)
  <figcaption markdown="1">表格的每一格对应一对 (输入转换时间, 输出负载)，查表就是 $\text{delay}=LUT[\text{input\_slew}][\text{output\_load}]$；落在格点之间时用双线性插值，先沿一个方向插两次、再沿另一个方向插一次。底注两点：输入转换越慢、负载越大，延迟越大；用一条线性公式代替这张表，会系统性地低估慢路径。</figcaption>
</figure>

## 实测：这些数到底多大

<figure markdown>
  ![DelayModel 读取 Vivado 时序数据的实测结果](../assets/figures/sta/timing-model-02-measured-values.webp)
  <figcaption markdown="1">某次 DelayModel::Vivado 的实测值（器件 xc7a100tftg256-3）：LUT 的多数弧在 0.097 ns 附近，约四分之一落在 0.21–0.25 ns；触发器 clk→Q 在 0.313–0.393 ns、setup 0.027 ns；MUXF7/MUXF8 走独立的弧；块 RAM 的 clk→out 约 1.846 ns。数量级说明：门延迟是几百皮秒，块 RAM 与跨层互连是纳秒级。</figcaption>
</figure>

## 一条路径在电路上长什么样

弧和表都是抽象说法，落到电路上就是两个寄存器，加中间那串门。

<figure markdown>
  ![一条时序路径：DFF → 两级逻辑 → DFF](../assets/figures/fig-timing-path.svg)
  <figcaption markdown="1">起点 DFF 的 q 穿过两级 AND，进终点 DFF 的 d。三段延迟依次是 $t_{\text{clk}\rightarrow q}$、$t_1$、$t_2$，再叠上终点寄存器的 setup 时间，就是这条路径的周期下界。x1、x2 是别的扇入，不影响这条路径的延迟，但每多一级门就多一段 $t$——这正是 AOCV 按逻辑深度打折的物理来源。</figcaption>
</figure>

<figure markdown>
  ![时序在网表上逐事件传播：t0 输入跳变、t1 n1 翻转、t2 n2 翻转](../assets/figures/sta/sta-02-event-propagation.webp)
  <figcaption markdown="1">逐事件推进：输入在 t0 跳变，按单元延迟依次算出 n1 在 t1 翻转、n2 在 t2 翻转，最后落到触发器的建立窗口里。</figcaption>
</figure>

- 每个节点的翻转时刻等于上游时刻加单元延迟，同一时刻的多个事件按时间先后出队。
- 这条链上累加出的 t2 就是数据到达时间，它与下一个时钟沿的距离决定 slack。
- STA 只是把这套累加搬到图上一次算完，不必真的跑激励。

## 从弧到频率：三步推导

有了每条弧的数，剩下的是一条固定的推导链：给每条边赋权 → 前向算到达时间 → 后向算要求时间 → 相减得 slack → 由 slack 反推周期与频率。

<figure markdown>
  ![从时序图到频率的五步推导](../assets/figures/sta/timing-model-03-derivation.webp)
  <figcaption markdown="1">五步走完：先建图并为 cell arc、net arc 赋权；再取一条路径做前向累加得到 arrival（图中 0.313 + 0.13 + 0.50 + … 一路加到 1.52 ns）；然后用时钟周期与 setup 约束算出 required；相减得 slack；最后 $T_{\min}=T_{\text{clk}}-\text{slack}$ 与 $f_{\max}=1/T_{\min}$ 把余量翻译成频率（约 1.92 GHz）。</figcaption>
</figure>

<figure markdown>
  ![slack 与频率的几何关系](../assets/figures/sta/timing-model-04-slack-geometry.webp)
  <figcaption markdown="1">把同一个周期画在时间轴上：数据必须在下一个时钟沿之前稳定，setup 那一小段把它再往前推，剩下没被用掉的那截就是 slack。周期缩短到 slack 被吃掉为止，就得到 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ 与 $f_{\max}=1/T_{\min}$——频率不是「算」出来的新量，而是 slack 的另一种写法。</figcaption>
</figure>

## 模型错了，频率就是假的

<figure markdown>
  ![模型缺失导致频率虚假](../assets/figures/sta/timing-model-05-false-frequency.webp)
  <figcaption markdown="1">一个 MMCM 同时给出 83.33 MHz 与 166.67 MHz 两个输出：若模型只覆盖其中一个域，或者把跨域那条 6 ns 的路径整个漏掉，工具照样会打印「时序满足」，而硬件读 ROM 会读错。工具说满足，前提是模型覆盖到了那条路径——频率的可信度不会超过模型的可信度。</figcaption>
</figure>

## 两种时钟模式与沿对

延迟给了边，还差一件事：时钟沿从哪算、跟哪个沿比。

<figure markdown>
  ![时序传播：时钟、到达时间与要求时间](../assets/figures/sta/timing-model-06-clock-modes.webp)
  <figcaption markdown="1">时序传播图：上半部分对比两种时钟模式，下半部分画两个传播方向。

  - 上半部分对比两种时钟模式：Ideal（理想，默认，布局布线之前用）把时钟网络延迟破弃、skew 记 0。
  - Propagated（传播，布局布线之后用）把时钟从源到发射与捕获触发器引脚的真实延迟都算进去，于是 $\text{clock skew}=t_d\text{ 捕获}-t_d\text{ 发射}$ 变成实测量。
  - 下半部分是两个方向：到达时间前向传播（每级用前一级的 transition 查本征延迟，形成「转换时间 → 延迟 → 新转换时间」的级联），要求时间后向传播（从输出端口/数据引脚出发，按建立或保持约束逐段扣减）。
  - 底部 $\text{slack}=\text{required}-\text{arrival}$，且两者都相对发射时钟沿记录。
  </figcaption>
</figure>

<figure markdown>
  ![建立与保持检查：沿对、预算与多周期](../assets/figures/sta/timing-model-07-edge-pairs.webp)
  <figcaption markdown="1">建立与保持检查：先定沿对与预算，再看多周期约束怎么挪沿。

  - 检查的本质是「为每个终点找一对最接近的有效沿」：同一时钟下发射沿在 0、捕获沿在 period，相隔一个周期。
  - setup 的预算是 $period$ 减去不确定性，判据是 $\text{slack}=\text{required}-\text{arrival}$，检查数据是否在捕获沿之前稳定。
  - hold 方向相反，判据是 $\text{slack}=\text{arrival}-\text{required}$，检查数据不会过早覆盖。
  - 底部是 `set_multicycle_path N`：建立把捕获沿后移 $N-1$ 个周期，保持默认不变，显式 `-hold` 时把保持的捕获沿前移 $N$ 个周期；路径报告里能直接看到 `launch_edge`、`capture_edge`、`clock_skew` 与 `multicycle`，说明这条路径被给了几个周期。
  </figcaption>
</figure>

## reticle 的时序模型：一个接口、三种实现

本章前面的数字来自 Liberty 表。4.x 讲过的那个 Rust 实现把同一件事抽象成一个更窄的接口：时序图只负责遍历，延迟一律向模型查询。

<figure markdown>
  ![Timing 模型在 reticle 流程中的位置](../assets/figures/reticle/reticle-23-timing-model-position.webp)
  <figcaption markdown="1">Timing 模型在 reticle 流程里的位置：从综合后网表一路走到频率。

  - 从综合后网表出发：先构建时序图（节点是引脚，边是 cell arc / net arc），此时边上只有连接关系、没有延迟数值。
  - 再对每条弧查询 DelayModel，得到 rising/falling × max/min 以及 slew，成为带权时序图。
  - 最后由 STA 做前向到达时间、后向要求时间，得到 slack 与 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$、$f_{\max}=1/T_{\min}$。
  - 底注：没有 Timing 模型，时序图只说明谁连谁，算不出多慢、更给不出频率。
  </figcaption>
</figure>

<figure markdown>
  ![DelayModel 接口只回答四类问题](../assets/figures/reticle/reticle-24-delaymodel-interface.webp)
  <figcaption markdown="1">DelayModel 接口只回答四类问题，且不知道时序图拓扑。

  - 接口被刻意做窄：cell_arc（单元类型、输入引脚、输出引脚、输入 slew、输出负载 → rising/falling 的 max、min、slew）、net_arc（线网与负载 → max_delay、min_delay）、pin_capacitance（引脚电容，影响前级延迟）、constraint（触发器 → setup、hold）。
  - 模型不知道时序图拓扑，只被查询；遍历归 STA，给数归模型。
  - 底部点明：UnitModel、LibertyModel、FpgaModel 都实现这四个查询。
  </figcaption>
</figure>

一条 cell arc 的返回结构落到数字上，就是六个值：

<figure markdown>
  ![每条弧携带的延迟参数](../assets/figures/reticle/reticle-25-arc-delay-params.webp)
  <figcaption markdown="1">一条 cell arc 的返回结构：两列六个值，外加级联传播与分列的理由。

  - 一条 cell arc 的返回结构拆成两列：rising 的 max_delay 0.313 ns、min_delay 0.201 ns、slew 0.045 ns，falling 的 0.297 ns、0.188 ns、0.041 ns。
  - 下半部分画级联传播——单元 A 的输出 slew 成为单元 B 的输入 slew，延迟 → slew → 下一级延迟形成链式依赖。
  - 底注解释为什么分 max/min（setup 走最慢、hold 走最快）与 rising/falling（拉高拉低可能不对称，单边沿建模会漏掉违例）。
  </figcaption>
</figure>

同一接口有三种实现，精度逐级变化：

<figure markdown>
  ![三种模型实现与精度层级](../assets/figures/reticle/reticle-26-three-models.webp)
  <figcaption markdown="1">同一接口的三种实现：三种模型各自的延迟算法。

  - UnitModel 令 cell arc delay = 1、net arc delay = 0，手算可验证但不反映真实器件，用于单元测试或无工艺库时的默认。
  - LibertyModel 读 `.lib` 二维查找表（轴为输入转换时间与输出负载），双线性插值得到延迟与输出 slew，是 ASIC 路径。
  - FpgaModel 按原语索引 SB_LUT4、TRELLIS_FF、MUXF7/MUXF8、BRAM，表外原语回退 UnitModel，占位符中的数字只是占位，不是表征数据。
  - 越往下越贴近真实硅片，也越依赖工艺数据。
  </figcaption>
</figure>

回到本章开头那句话：延迟是查出来的。查谁、查什么形状的表、查不到时退化成什么，由模型决定；而模型的可信度，就是频率的可信度。

## 下一步

时序模型给的是名义值，真实硅片上还有偏差要计入，见 [3.7 OCV：片上变异](18-ocv.md)；而模型拿到的 RC 本身来自几何，见 [3.6 寄生提取（PEX）](17-pex.md)。

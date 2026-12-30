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
  <figcaption>表格的每一格对应一对 (输入转换时间, 输出负载)，查表就是 $\text{delay}=LUT[\text{input\_slew}][\text{output\_load}]$；落在格点之间时用双线性插值，先沿一个方向插两次、再沿另一个方向插一次。底注两点：输入转换越慢、负载越大，延迟越大；用一条线性公式代替这张表，会系统性地低估慢路径。</figcaption>
</figure>

## 实测：这些数到底多大

<figure markdown>
  ![DelayModel 读取 Vivado 时序数据的实测结果](../assets/figures/sta/timing-model-02-measured-values.webp)
  <figcaption>某次 DelayModel::Vivado 的实测值（器件 xc7a100tftg256-3）：LUT 的多数弧在 0.097 ns 附近，约四分之一落在 0.21–0.25 ns；触发器 clk→Q 在 0.313–0.393 ns、setup 0.027 ns；MUXF7/MUXF8 走独立的弧；块 RAM 的 clk→out 约 1.846 ns。数量级说明：门延迟是几百皮秒，块 RAM 与跨层互连是纳秒级。</figcaption>
</figure>

## 从弧到频率：三步推导

有了每条弧的数，剩下的是一条固定的推导链：给每条边赋权 → 前向算到达时间 → 后向算要求时间 → 相减得 slack → 由 slack 反推周期与频率。

<figure markdown>
  ![从时序图到频率的五步推导](../assets/figures/sta/timing-model-03-derivation.webp)
  <figcaption>五步走完：先建图并为 cell arc、net arc 赋权；再取一条路径做前向累加得到 arrival（图中 0.313 + 0.13 + 0.50 + … 一路加到 1.52 ns）；然后用时钟周期与 setup 约束算出 required；相减得 slack；最后 $T_{\min}=T_{\text{clk}}-\text{slack}$ 与 $f_{\max}=1/T_{\min}$ 把余量翻译成频率（约 1.92 GHz）。</figcaption>
</figure>

<figure markdown>
  ![slack 与频率的几何关系](../assets/figures/sta/timing-model-04-slack-geometry.webp)
  <figcaption>把同一个周期画在时间轴上：数据必须在下一个时钟沿之前稳定，setup 那一小段把它再往前推，剩下没被用掉的那截就是 slack。周期缩短到 slack 被吃掉为止，就得到 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ 与 $f_{\max}=1/T_{\min}$——频率不是「算」出来的新量，而是 slack 的另一种写法。</figcaption>
</figure>

## 模型错了，频率就是假的

<figure markdown>
  ![模型缺失导致频率虚假](../assets/figures/sta/timing-model-05-false-frequency.webp)
  <figcaption>一个 MMCM 同时给出 83.33 MHz 与 166.67 MHz 两个输出：若模型只覆盖其中一个域，或者把跨域那条 6 ns 的路径整个漏掉，工具照样会打印「时序满足」，而硬件读 ROM 会读错。工具说满足，前提是模型覆盖到了那条路径——频率的可信度不会超过模型的可信度。</figcaption>
</figure>

## 下一步

时序模型给的是名义值，真实硅片上还有偏差要计入，见 [3.7 OCV：片上变异](18-ocv.md)；而模型拿到的 RC 本身来自几何，见 [3.6 寄生提取（PEX）](17-pex.md)。

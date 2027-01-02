---
title: "门控、时钟树与 slack"
description: "时钟门控省下的动态功耗与它的代价、时钟树的缓冲/扇出/偏斜，以及 slack 的两种检查与它如何换算出最高频率。"
---

# 门控、时钟树与 slack

时钟是整块芯片上翻转最频繁的网络，省电与限速都从它下手。这一页讲门控、树与 slack 三件事。

## 时钟门控：省电与代价

时钟是整块芯片翻转最频繁的网络，前面说它常占动态功耗的 20%~40%。门控（clock gating）就是把这部分翻转按需关掉：用一个使能信号决定时钟要不要送到下游。

<figure markdown>
  ![时钟门控原理](../../assets/figures/clock/clock-gating-01-principle.webp)
  <figcaption markdown="1">左边是没有门控的触发器：时钟一直在翻转，即使数据不变；右边在时钟路径上加一个受 EN 控制的与门，EN 为低时时钟停摆，触发器不再翻转。</figcaption>
</figure>

- 底部一句点明本质——用使能信号控制时钟是否送到下游，被关掉的分支不再产生动态翻转功耗。

<figure markdown>
  ![省电来自哪里](../../assets/figures/clock/clock-gating-02-power.webp)
  <figcaption markdown="1">$\alpha$ 是翻转活动率，门控直接把它压到 0。</figcaption>
</figure>

- 无门控时，时钟树与触发器每个时钟沿都翻转，$\alpha\approx 1$。
- 门控之后，被关断的分支不再翻转，$\alpha\to 0$，这一项功耗随之消失。

- 下方三段说明作用范围——时钟树网络与触发器时钟端可以被直接消除，数据通路不受影响；末行强调省电量取决于被关断部分的电容与关断时间比例，不按门控单元个数计算。

<figure markdown>
  ![门控对时序的影响](../../assets/figures/clock/clock-gating-03-timing-impact.webp)
  <figcaption markdown="1">门控单元本身就是时钟路径上的一个延迟源：门控后新增 $t_{\text{gote}}$，但各分支由同一个门控点分出、同源分叉，偏斜反而更小。</figcaption>
</figure>

- 下面的表把影响分开列：setup 余量仍然充足，hold 需要重新核算，skew 减小。

!!! warning "使能信号的时序风险"
    门控单元把 EN 直接接进时钟路径，EN 若在时钟有效沿附近变化，输出可能被削出半个脉冲，下游触发器就会采到宽度不足的时钟。所以集成时钟门控单元（ICG，integrated clock gating cell）内部用「时钟低电平期间采样」的锁存器锁住 EN：使能信号必须像数据一样满足建立/保持要求，CTS 阶段还要确认门控单元被放在树上的正确位置，不引入额外 skew。

## 时钟树：缓冲、扇出与偏斜

CTS 干的事说白了是「用缓冲器把一棵树搭出来」，所以先把缓冲器本身看清楚。

<figure markdown>
  ![缓冲器：放大驱动能力的电路](../../assets/figures/clock/clock-tree-01-buffer-basics.webp)
  <figcaption markdown="1">缓冲器是「一个输入、多个同相输出」的电路：输出与输入同相，驱动电流被放大。</figcaption>
</figure>

- 右上对比「1 驱动 1」与「1 驱动 4」——扇出越大，需要的驱动能力越强；中部分层插入缓冲器，把高扇出网络拆成多级、逐级增大驱动；底部时间轴对比短路径与长路径的到达差，那段差就是 skew。

<figure markdown>
  ![多级分叉：从一条长链到一棵树](../../assets/figures/clock/clock-tree-02-fanout-tree.webp)
  <figcaption markdown="1">一条要驱动大量负载的长链，会被改写成一根分层的树：根缓冲器只驱动下一层的少数几个缓冲器，它们再各自驱动更下一层，负载被逐级拆小，每一级的上升沿仍然陡。</figcaption>
</figure>

- 这也是「时钟树」这个名字的来历——不是一条线，而是一棵树。

<figure markdown>
  ![偏斜：让所有触发器尽量同时收到时钟](../../assets/figures/clock/clock-tree-03-skew.webp)
  <figcaption markdown="1">插入前，各分支走各自 fabric 线，路径长短不齐，到达时间散开；插入 BUFG 后各分支从同一个缓冲器出发、路径对称，到达时间靠拢。</figcaption>
</figure>

- 中间的时间轴把两种情形画在一起对比，公式是 $\text{skew}=t_{\text{capture}}-t_{\text{launch}}$，底注说明偏斜越小，时序预算里能留给数据的裕量越多。

<figure markdown>
  ![STA 里的时钟偏斜：propagated 模式](../../assets/figures/clock/clock-tree-04-propagated-skew.webp)
  <figcaption markdown="1">做完 CTS 后 STA 必须切到 propagated 模式，下方对照两种模式。</figcaption>
</figure>

- 时钟沿不再按理想波形假设，而是从时钟源沿实际缓冲器与线延迟算到每个触发器的时钟引脚，$\text{skew}=t_{\text{clk,capture}}-t_{\text{clk,launch}}$ 由真实的到达时间相减得到。
- 下面的对照表列出 ideal 与 propagated 两种模式的差别——前者假设时钟瞬时到达、只算逻辑延迟，后者把时钟网络自己的延迟也算进 setup/hold。

## slack：余量、两种检查与最高频率

<figure markdown>
  ![slack 的定义](../../assets/figures/sta/slack-01-definition.webp)
  <figcaption markdown="1">slack 被写成两个时间的差：数据实际到达的时间（arrival）与它被要求到达的时间（required）。</figcaption>
</figure>

- 图里把两边的构成逐项拆开，底部的 $\text{slack}=\text{required}-\text{arrival}$ 是后面所有讨论的起点——正值为余量，负值为违例。

<figure markdown>
  ![两种检查，两种 slack](../../assets/figures/sta/slack-02-setup-hold.webp)
  <figcaption markdown="1">setup 与 hold 两种检查各用一条公式，方向正好相反。</figcaption>
</figure>

- setup 用最慢路径算 $\text{slack}_{\text{setup}}=\text{required}_{\text{setup}}-\text{arrival}_{\max}$：为负说明信号来不及在捕获沿之前稳定。
- hold 用最快路径算 $\text{slack}_{\text{hold}}=\text{arrival}_{\min}-\text{required}_{\text{hold}}$：为负说明新值来得太快、旧值尚未锁稳。
- 两个公式的方向正好相反，所以时序模型必须同时提供 max_delay 与 min_delay。

<figure markdown>
  ![slack 正负的含义](../../assets/figures/sta/slack-03-positive-negative.webp)
  <figcaption markdown="1">同一个 slack 数值，正负与量级读起来完全不同：正得越多余量越大；接近零说明这条路径已经贴着极限；负值则是违例，报错工具会把它排在最前面。判断该不该动手修，先看它落在哪一档。</figcaption>
</figure>

<figure markdown>
  ![从 slack 到最高频率](../../assets/figures/sta/slack-04-fmax.webp)
  <figcaption markdown="1">四条路径的 slack 对比，由最负的一条推出整个设计的 fmax。</figcaption>
</figure>

- 四条路径的 slack 摆在一起，最负的那条就是关键路径（图中的 path C，slack 为负）。
- 由 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ 代入它得到 $T_{\min}=T_{\text{clk}}+0.3\ \text{ns}$，再由 $f_{\max}=1/T_{\min}$ 得到整个设计的最高频率。
- 一个设计的 fmax 由 slack 最差的那条路径单独决定。

## 下一步

时序收敛之后，单元位置、时钟树、buffer 都已经定下来，剩下的就是把这些连接真正画成金属。这一节也是本流程里唯一可能「推翻前面结论」的步骤——布线引入的寄生会让 slack 变化，见 [3.4 布线](../routing/01-problem.md)。

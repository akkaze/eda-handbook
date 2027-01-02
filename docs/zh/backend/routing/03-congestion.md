---
title: "布线：时序与拥塞信号"
description: "slack 如何变成布线权重、halo 间距惩罚如何把线推开，以及拥塞从绕线变长到 DRC 与良率的四层代价。"
---

# 布线：时序与拥塞信号

这一页讲布线器动手之前能看到的三个信号：slack（时序余量，路径的到达时间与要求时间之差，非负才不违例）、光晕与拥塞代价。

## slack 如何驱动布线决策

布线器并不把所有线平等对待，它拿到的全局优先级信号就是 slack。

<figure markdown>
  ![slack 是布局布线的全局优先级信号](../../assets/figures/sta/slack-05-routing-priority.webp)
  <figcaption markdown="1">STA 输出的每条路径 slack 被四处消费，同一份 slack 驱动四处决策。</figcaption>
</figure>

- 时序报告按 slack 排序，列出最差的 N 条。
- 布线反馈把 slack 变成网线权重 $w_e=1+\beta/\max(\varepsilon,\text{slack}_e)$，slack 越小权重越大。
- 时序抢占判据是 $\text{slack}_{\text{crit}}+\text{margin}<\text{slack}_{\text{norm}}$，满足时关键线可以抢非关键线的资源。
- 拆线重布按 slack 排序，先拆 slack 大的。

同一个 slack，除了排序与权重，还会被当成回路里的反馈信号。

<figure markdown>
  ![时序反馈闭环](../../assets/figures/routing/feedback-01-slack-loop.webp)
  <figcaption markdown="1">时序反馈闭环：从实际延时算出 slack，再按 slack 加权回填，迭代到全部非负。</figcaption>
</figure>

- 布局布线出结果后提取实际走线与单元延时，算出每条路径的 $\text{slack}=T_{\text{req}}-T_{\text{arr}}$。
- 只要存在负 slack 的关键路径，就按 $w_e=1+\beta\cdot(1/\max(\varepsilon,\text{slack}_e))$ 提升关键网线权重，回填给布局代价 $C$ 与 A\* 的 $h(n)$。
- 重新布局布线，直到全部非负才判定时序收敛。
- 底注：$\beta$ 控制时序驱动强度，$\varepsilon$ 防止除零，只有负 slack 或最紧的路径才被加权。

## 光晕：为什么要给邻近的线留空

这就是为什么需要光晕（halo，给每条线预留的最小净空）：间距不是审美问题，而是电容问题，两条线靠得越近，耦合电容越大，串扰与延迟都跟着变。

<figure markdown>
  ![光晕从哪里来](../../assets/figures/routing/routing-halo-01-origin.webp)
  <figcaption markdown="1">左边是网格布线</figcaption>
</figure>

- 每条线被固定在轨道上，间距由轨道决定，耦合量可算；右边是 gridless 的可变间距：线可以放在任意位置，间距 $s$ 变成一个连续变量，而耦合电容随 $1/s$ 上升——自由度越高，越要靠一个显式的惩罚项把线推开，否则优化器会把它们挤在最短路径上。

<figure markdown>
  ![光晕惩罚项怎么写](../../assets/figures/routing/routing-halo-02-cost-term.webp)
  <figcaption markdown="1">光晕惩罚项怎么写：在总代价里加一项随距离衰减的间距罚分。</figcaption>
</figure>

- 总代价里加一项：$\text{cost}(e)=w_{\text{len}}\cdot\text{length}+w_{\text{cong}}\cdot\text{congestion}+w_{\text{halo}}\cdot\text{halo}(e)$。
- 其中 $\text{halo}(e)=\sum_i 1/\max(s_{\min},s_i)^2$，把每条邻线的间距折算成一个随距离衰减的罚分。
- 底注给出调参的两种失败：$w_{\text{halo}}$ 太小等于没有约束，线会挤成一束；太大则布线器宁可绕远也不肯靠近，线长与拥塞一起变差。

<figure markdown>
  ![惩罚项如何推动迭代](../../assets/figures/routing/routing-halo-03-iteration.webp)
  <figcaption markdown="1">迭代过程可以量化</figcaption>
</figure>

- 第 0 轮线被挤到 $s=1.0\,s_{\min}$，halo 罚分最高；第 $k$ 轮线被推开到 $s=1.8\,s_{\min}$，罚分下降但仍在微调；收敛时 $s\ge 2.5\,s_{\min}$，没有间距违例，$\sum\text{halo}(e)$ 沿迭代单调下降。

- 终止条件写在最下面：间距违例数为零，或连续 $K$ 轮总代价变化小于阈值。

## 拥塞的四层代价

拥塞不是「布线失败」的同义词，它是逐层加价的成本：先让每根线变贵，再让迭代变慢，然后吃掉时序预算，最后变成 DRC 与良率问题。

<figure markdown>
  ![拥塞的第一层影响：绕线变长](../../assets/figures/routing/congestion-01-detour.webp)
  <figcaption markdown="1">热点区域的线被挤到外围：线变长、通孔变多、被迫占用更高的金属层。</figcaption>
</figure>

- 图中给的两组量级是线长 +20%~40%、通孔 +15%~30%，底注点明这一层的本质——拥塞不会让布线直接失败，它先让每一根线都变贵。

<figure markdown>
  ![拥塞的第二层影响：迭代收敛变慢甚至失败](../../assets/figures/routing/congestion-02-convergence.webp)
  <figcaption markdown="1">每轮抬高拥塞代价、迫使网线改道，直到所有节点的 $over(n)$ 归零：迭代 0 时 $over=3$，迭代 1~3 降到 $over=1$，迭代 4~6 才收敛到 0。</figcaption>
</figure>

- 下面的曲线画的是总溢出量沿迭代下降；拥塞越重曲线下降越慢，轮次与运行时间一起增加，超过迭代上限仍未归零就判定布线失败。

<figure markdown>
  ![拥塞的第三层影响：时序预算被绕行吃掉](../../assets/figures/routing/congestion-03-timing-budget.webp)
  <figcaption markdown="1">同一条关键路径：无拥塞时延迟 1.2 ns、slack 为 +0.6 ns；有拥塞时被迫绕行，延迟涨到 2.1 ns、slack 变成 −0.3 ns。</figcaption>
</figure>

- 时间轴上把「绕行吃掉的部分」单独标出来——拥塞不只是绕路问题，它直接把关键路径的余量消耗掉，之后只能靠时序驱动抢占去抢资源。

<figure markdown>
  ![拥塞的第四层影响：DRC 与良率风险](../../assets/figures/routing/congestion-04-drc-yield.webp)
  <figcaption markdown="1">空间不够时线只能挤在一起：相邻线过近导致串扰与短路风险上升（间距违例）；过孔堆叠过多带来天线效应，需要插二极管或跳层；反复跳层又让通孔数量与电阻上升。</figcaption>
</figure>

- 底部把这条链条写全：拥塞 → 绕线与挤压 → DRC 违例 → 修复迭代 → 面积与成本上升。

## 下一步

有了信号，下一页看算法内核怎么用它们消除争用：协商、拆线与拓扑，见 [3.4.4 协商、拆线与拓扑](04-negotiation.md)。

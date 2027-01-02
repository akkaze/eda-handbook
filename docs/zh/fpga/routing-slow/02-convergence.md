---
title: "搜索、收敛与实测"
description: "A\\* 的单网搜索代价、收敛为什么是慢循环、一次实测的耗时构成、四个根源如何相乘叠加，以及和 ASIC 布线相比差在哪。"
---

# 搜索、收敛与实测

剩下两个根源都在「一轮又一轮」里：单根线的搜索代价，和收敛本身要跑的轮数。

## 根源三：A\* 的搜索代价

每根网线的路径搜索通常用 A\*，代价函数里嵌入当前拥塞惩罚与历史代价。A\* 的最坏复杂度是 $O(|E_{\text{graph}}|)$——**一根线就可能遍历大半个资源图**。

空旷区里启发值指向终点，A\* 很快锁定方向；拥塞区里每条绕行都"看起来要绕"，开放集迅速膨胀。

<figure markdown>
  ![空旷区扩展少，拥塞区扩展多](../../assets/figures/fig-routing-astar.svg)
  <figcaption markdown="1">左边像高速直开，右边像早高峰迷宫：每到一个路口都要停下来看看哪条能走。</figcaption>
</figure>

启发式本身也有张力：为了保持可采纳性（不高估真实代价），它对搜索的引导强度有限；而改成加权启发（例如调 `ASTAR_WEIGHT`）能加速单次搜索，却可能牺牲线长与延时，反过来制造更多拥塞、增加轮次。

## 根源四：收敛是一个缓慢的迭代过程

协商拥塞的主循环是：**布完全部网线 → 统计超容 → 抬高拥塞代价 → 重新布线**，直到不再有资源超容。收敛速度取决于代价更新策略。

循环内部是四个动作：以 PathFinder 式的协商拥塞为顶层策略，A\* 搜索具体路径。

<figure markdown>
  ![reticle 布线：协商拥塞与拆线重布](../../assets/figures/reticle/reticle-31-routing-loop.webp)
  <figcaption markdown="1">以 PathFinder 式的协商拥塞为顶层策略、A\* 搜索具体路径的四步布线循环。</figcaption>
</figure>

- 循环四步：构建 Steiner 树 → A\* 路径搜索 → 拥塞代价更新 → 拆线重布，迭代直至无冲突。
- 左侧说明协商拥塞：迭代初期允许网线过度使用共享资源，拥塞资源的代价随迭代上升，迫使后续搜索选择更宽松的路径。
- 右侧说明拆线重布：当网线布不通、或关键网线需要被占用的资源时，拆掉不重要的网线让关键线先布，被拆网线重新排队重试并有上限保证终止。
- 底注：Steiner 树为多引脚网线构建近似最优的最短连接树，A\* 与 Gridless 支持无网格布线，按占用地图与线间距规则生成拆线走线。

<figure markdown>
  ![超容量随迭代下降，末段可能回升](../../assets/figures/fig-routing-convergence.svg)
  <figcaption markdown="1">先快后慢，还可能在后期回升——这不是绘图夸张，是协商布线的真实收敛形态。</figcaption>
</figure>

参数是个两难：$\mu$ 太小，收敛要很多轮；$\mu$ 太大，过早把线推离合理区域，引发新冲突。更麻烦的是**不稳定**：迭代次数增加不一定持续改善，某些设计上后期拥塞反而上升，布线器只能在"继续迭代"和"接受一个未完全干净的解"之间取舍。

具体到一条通道，收敛长这样：先把超容的边变贵，再让最贵的那根线改道，然后重新统计。

<figure markdown>
  ![拆线重布的三轮](../../assets/figures/fig-ripup-rounds.svg)
  <figcaption markdown="1">轮 0 三根线挤进 n5；轮 1 只涨价、不改道；轮 2 e2 改走 n7，over 归零。真实设计里这个循环要重复很多轮。</figcaption>
</figure>

注意图中"涨价但不改道"的那一轮：协商布线的代价信息就是这样一轮一轮传下去的，单轮里看不到任何改善，但下一轮才有线愿意动。

## 实测：第一遍就几百秒

reticle 的 Xilinx 7 系列布线器有一个可对照的数据：**第一遍布线的前 5000 根网线耗时 553 秒**（项目实测记录，非官方基准）。完整设计通常有数万根网线，所以第一遍就可能数千秒——这还没算后续消除拥塞的多轮拆线重布。

<figure markdown>
  ![553 秒与时间构成](../../assets/figures/fig-routing-time.svg)
  <figcaption markdown="1">时间主要花在 A\* 搜索上；代价更新与拆线重布队列也不可忽略。</figcaption>
</figure>

## 四个根源如何叠加

把上面四件事放到一条链上，就能看出为什么"每个环节都还行，整体却很慢"。

<figure markdown>
  ![四个根源串成一条链](../../assets/figures/fig-routing-stack.svg)
  <figcaption markdown="1">三个因子相乘而不是相加</figcaption>
</figure>

- $N_{\text{nets}} \times t_{\text{search}} \times k_{\text{rounds}} \approx \text{数千秒}$。

| 根源 | 机制 | 为什么拖慢 | 能并行吗 |
| --- | --- | --- | --- |
| 组合复杂性 | 上万根线共享一张离散图 | 问题本身是难解的组合优化 | 理论上可分治，代价是质量 |
| 串行 + 顺序依赖 | 一次一根，先布者改变后布者代价 | 并行会破坏"看到最新代价"的前提 | 难以直接并行 |
| A\* 搜索代价 | 拥塞区扩展节点爆炸 | 单根线的搜索就不便宜 | 单根线内部可并行，收益有限 |
| 迭代收敛 | 价格逐轮抬升，改道引发新冲突 | 轮次多且不保证单调改善 | 轮与轮之间强依赖 |

把整条流水线串成闭环，就是下面这张图：布局与布线不是一次性的，时序不达标还要回去再来一轮。

<figure markdown>
  ![核心流程：从网表到时序收敛](../../assets/figures/reticle/reticle-27-core-flow.webp)
  <figcaption markdown="1">pack → place → route → 时序收敛，不达标就回环。</figcaption>
</figure>

- pack 把细粒度单元装进 BEL；place 是模拟退火式布局，代价含线长与时序。
- route 是协商式布线主循环，资源冲突时反复拆线重布。
- 最后进 `timing_closure` 做时序收敛（timing closure，把全部路径的 slack 修到非负）；不达标就带着时序反馈回到布局与布线。

- 四个阶段共享同一份架构数据（.arch 里的 grid 与 TileType），所以每一步都能算出真实的延迟与占用。

再画成一张流水线，能看清每一步的输出是什么：

<figure markdown>
  ![子图 A：总流水线](../../assets/figures/reticle/reticle-29-pipeline.webp)
  <figcaption markdown="1">综合后网表（IR + 约束）分三段</figcaption>
</figure>

- ① 解析布局 → 模拟退火 → 阈值接受细化，输出每个单元的坐标 $(x,y)$；② 协商拥塞迭代（A\* 搜索 + 拆线重布），输出每根网线的资源路径，也就是实际走线；③ 时序提取与 STA（static timing analysis，静态时序分析），算出每条路径的 slack（时序余量，required − arrival）、识别关键路径。

- 若 slack 小于 0，就带着时序反馈回到布局与布线再跑，最后才输出比特流与报告。

## 和 ASIC 布线对比

同样的"给网线找路"，ASIC 与 FPGA 的处境完全不同。

<figure markdown>
  ![连续空间的树 vs 离散格点上的路径](../../assets/figures/fig-routing-asic-vs-fpga.svg)
  <figcaption markdown="1">左边是在空地上画线，只要不太挤；右边是在画满格子的棋盘上，每颗棋子都要找一条不撞子的路。</figcaption>
</figure>

- **ASIC**：连续几何空间，可以任意角度与位置走线，容量约束相对宽松，优化目标以线长和 RC 为主，全局阶段可用解析或近似方法快速求解；
- **FPGA**：预固定的离散资源图，只能走已有的 wire 与 pip，容量多为 1，冲突尖锐，每根线的选择直接改变别人的可用资源，必须靠迭代协商消除冲突。

这一章的图来自 reticle 项目的后端讲解。器件结构与架构数据库见 [4.1 FPGA 与 ASIC](../fpga-basics/01-inside.md)，工具链与位流生成见 [4.2 用 nextpnr 走完一条流程](../nextpnr/01-nextpnr.md)，延迟数值从哪来见 [3.8 时序模型：延迟从哪来](../../backend/timing-model/01-arcs.md)。

## 一句话总结

> 上万根线挤在一张容量为 1 的离散棋盘上；布线器只能一根一根来，先走的改变后走看到的路况；每根线在拥塞区都要四处试探；堵了还要一轮一轮涨价让线改道。三者相乘就是布线慢的根源：$T_{\text{route}} \approx N_{\text{nets}} \times t_{\text{search}} \times k_{\text{rounds}}$。

这不是某个环节的实现效率问题，而是**在离散、有限、高冲突的资源空间里寻找全局无冲突路径分配**这一组合优化问题的结构决定的。

想动手感受这个代价，回到 [4.2 用 nextpnr 走完一条流程](../nextpnr/01-nextpnr.md)，在 log 里找到 `Routing` 那一段的耗时；想补理论，[3.4 布线](../../backend/routing/01-problem.md) 讲了全局/详细布线的分工，[6.1 概念手册](../../concepts/01-design.md) 里有拥塞与 HPWL 的定义。

## 下一步

想再看一遍工具链本身，回到 [4.2 用 nextpnr 走完一条流程](../nextpnr/01-nextpnr.md)；想补理论，[3.4 布线](../../backend/routing/01-problem.md) 讲了全局与详细布线的分工。

---
title: "布线：问题、层与容量"
description: "布线为什么是组合优化难题：全局与详细两层分工、track / pitch / via 等术语、每层规则的四个类别，以及 gcell 的容量从哪来。"
---

# 布线：问题、层与容量

前面所有步骤都还在「逻辑上」摆放东西：单元有了尺寸、有了坐标，时钟有了树。布线（routing）是第一个真正把连接变成几何的环节——每条网变成一串金属段与通孔，同时不能碰到别人的线、不能违反间距、不能把栅氧打穿。

它也是后端里最像经典算法问题的一步：给定层栈、规则与端点，找出满足约束的路径。


## 一句话定义，以及它为什么难

**布线问题**：在给定的金属层栈与设计规则（design rule）下，为网表里每条网找一条连通的几何路径，满足宽度、间距、通孔与面积规则，且不同网的路径互不短路。

它难在两处。第一，它是组合优化问题——把「路径选择」形式化之后，判定是否存在合法布线属于 NP 完全类。第二，规模大：一条中等设计的网表有几十万条网、千万量级的图元，规则还随层与方向变化。所以实际工具一律是「分解 + 迭代」，而不是一次求解。

## 全局与详细：先把问题拆成两层

<figure markdown>
  ![布线的四个阶段](../../assets/figures/fig-routing.svg)
  <figcaption markdown="1">从引脚出发，先在 gcell 粗网格上分配通道（global routing），再在 track 上确定精确几何与 via（detailed routing），最后跑 DRC 与天线检查。</figcaption>
</figure>

- 红色回环是 rip-up & reroute：违例的网被拆掉重布，直到收敛。

- **全局布线（global routing）**：把 core 切成 gcell（grid cell，把芯片核心区切成的小方格，容量与拥塞都以格为单位统计），只决定每条网穿过哪些 gcell、进出哪个边。此时还不知道精确坐标，但能算出每格的用量与容量（usage / capacity，这一格已用掉与最多可用的走线数），从而做拥塞控制。它决定了详细布线有没有解。
- **详细布线（detailed routing）**：在每层的 track 网格上落具体坐标，处理间距、通孔、层间对齐与所有 DRC 规则。它才是真正「画线」的一步。

$$\mathrm{usage}(g)\le \mathrm{capacity}(g)\quad \forall g \in \text{gcells}$$

全局布线把上面这个约束尽量满足；满足不了的格子就是溢出（overflow，需求超过容量，详细布线到这里大概率布不通），会在报告里标成热点。

布线真正要跑的是五步，全局与详细只是其中相邻的两步。

<figure markdown>
  ![布线的五个步骤](../../assets/figures/routing/route-steps-01-five-steps.webp)
  <figcaption markdown="1">五步</figcaption>
</figure>

- 布线前准备（读 DEF（design exchange format，记录单元位置与布线几何的数据格式）、工艺文件、时序约束，建立网格与资源图）→ 全局布线（在网格上规划大致路径）→ 详细布线（分配具体轨道与通孔）→ 修间距与短路（局部改道或换层）→ 布线后优化（压缩线长、修时序）。

- 下面一行是这张图的要点：相邻两步之间都会来回迭代，实际不是单向流水线。

<figure markdown>
  ![全局布线：先在网格上规划路径](../../assets/figures/routing/route-steps-02-global.webp)
  <figcaption markdown="1">全局布线把芯片切成 G-cell 网格，只决定每根网线大致经过哪些格子、每格的容量占多少，不画实际金属线。</figcaption>
</figure>

- 它关心的是容量与拥塞：每根网线标出「已用容量 / 总容量」，超过容量的格子就是之后详细布线会失败的预警。

<figure markdown>
  ![详细布线：把路径变成真实金属线](../../assets/figures/routing/route-steps-03-detailed.webp)
  <figcaption markdown="1">详细布线把全局路线落成真实的几何：在具体轨道上分配线段、在换层处插入通孔、把线接到标准单元的引脚上。</figcaption>
</figure>

- 这一步必须遵守每一层的设计规则，所以全局布线里「看起来有路」的走法，到这一层可能完全走不通。

<figure markdown>
  ![布线后检查：间距违规与修复](../../assets/figures/routing/route-steps-04-post-check.webp)
  <figcaption markdown="1">布完要逐项检查：间距违例（两条线靠得太近）、短路（不同网络连到一起）、开路（本该连的没连上）。</figcaption>
</figure>

- 修复手段是局部改道或换层，每改一次都要重新检查受影响的区域——这也是布线很少一次收敛的原因。

## 术语

| 术语 | 含义 |
| --- | --- |
| track | 每层金属上等间距的走线通道，布线只能在 track 上 |
| pitch | 相邻 track 的间距（含线宽与最小间距） |
| via | 连接相邻两层的通孔，换层必须打 |
| preferred direction | 层的优选方向，通常 met1 水平、met2 垂直，交替排列 |
| NDR | 非默认规则，对特定网（时钟、差分）放宽线宽/间距 |
| antenna | 刻蚀过程中长金属积累电荷、可能击穿栅氧的效应 |
| crosstalk | 相邻线之间的耦合电容引起的干扰 |
| DRC / DRV | 设计规则违例，前者指几何，后者也泛指时序侧的规则越限 |

层方向交替的约定很关键：它让相邻层的走线天然正交，减少同向平行走线造成的串扰，也让「换层 = 转向」成为布线器的基本动作。

网线（net）是整个布线问题的主角，它的计量口径值得先弄清楚。

<figure markdown>
  ![什么是网线](../../assets/figures/routing/net-01-definition.webp)
  <figcaption markdown="1">一根网线 = 一个驱动端与它所有负载端共用的电气连接。</figcaption>
</figure>

- 左图例子里 A 驱动 B、C，算一根（net1，$\text{fanout}=2$）；D 驱动 FF，算一根（net2）；跨模块那段是 net3。
- 底部写明口径：网线数按连接关系统计，与引脚数不同，同一信号的多个负载仍算同一根网线。

<figure markdown>
  ![有多少网线：按 fanout 统计](../../assets/figures/routing/net-02-count.webp)
  <figcaption markdown="1">网线数用 $\text{N\_net}=\text{引脚总数}-\text{驱动端重复计数}$ 算，例子里 4 个引脚、3 个连接关系，所以是 3 根网线。</figcaption>
</figure>

- 右侧按 fanout 统计的分布（图中数值为示例，不是实测数据）说明大多数网线只驱动一两个负载、平均 fanout 很小；而高 fanout 的少数网线最需要 Steiner 树（Steiner tree，允许在引脚之外插入分支点、使总线长最短的连线树）与协商拥塞去分配资源。

<figure markdown>
  ![布线区域：层、轨道与通孔](../../assets/figures/routing/route-layers-01-track-via.webp)
  <figcaption markdown="1">布线发生在堆叠的金属层里：相邻层的首选方向交替（横向、纵向），每条线只能走在自己层上的轨道里，跨层必须打通孔；标准单元占用的区域在上方留出布线通道。</figcaption>
</figure>

- 高层线宽大、电阻低，适合长距离与全局网络，但通孔本身也是电阻与良率风险。

## 一条规则有多细

设计规则远不止「线不能挨太近」。布线器要处理的规则至少有四类：

- **宽度（width）**：每层的最小线宽，以及不同用途网（时钟、电源）的推荐线宽；
- **间距（spacing）**：同层两条线的最小距离，通常随线宽升高而增大（宽线需要更宽的间距）；
- **凹口与端头（notch / end-of-line）**：同一形状上的小缺口、线端到线端的距离各有单独阈值；
- **通孔相关（via enclosure / cut spacing）**：金属必须比通孔四周多包一圈，通孔之间也要间距。

这些规则以表格形式写在 tech LEF（library exchange format，工艺与单元的抽象描述文件，含各层规则与阻挡区）的分层定义里。布线器每落一段线都要查表，这也是详细布线比全局布线慢两三个数量级的原因。

## 容量的算术

一个 gcell 的布线容量不是随意给的，它由「这个格子里有几条 track、这些 track 有多少可用于信号」决定：

$$\mathrm{capacity}(g)\approx\sum_{l\in \text{layers}} \mathrm{usable\_tracks}(g,l)$$

`usable` 要去掉被电源网格（PDN，power distribution network，供电的金属网格）、macro 阻挡区（OBS，obstruction，macro 内部不许布线的区域）、以及已有布线占掉的部分。所以 PDN 铺得越粗，信号可用的容量越少——这也是 floorplan 阶段就要把 PDN 定下来的原因之一。

## 真实工具眼里的物理结构

容量、gcell、DRV 都不是抽象名词。以 TritonRoute 为例，它们一一对应到版图上的三样东西：芯片分区、GCell 网格、布线层剖面。

<figure markdown>
  ![TritonRoute 作用的物理结构](../../assets/figures/routing/tritonroute-01-physical.webp)
  <figcaption markdown="1">从芯片分区到 GCell 网格再到布线层剖面，DRV 是真实版图上的短路与间距违规。</figcaption>
</figure>

- **芯片分区与 Tile**：`FlexDR` 把一个 Tile 派给一个 `FlexDRWorker`；Tile 内是标准单元行，外面一圈是 IO。
- **GCell 网格**：worker 在自己那块 Tile 上取 2×2 个 GCell 当一个立方体搜索单元（`FlexGridGraph` 的节点），遇到顽固违规时退回 1×1，代价是更慢。
- **布线层剖面**：M1 / M2 横向、M3 / M6 纵向，通孔连接相邻层；高层适合长距离，低层接标准单元引脚，M6 常用于复位一类的全网。
- **DRV 的两个来源**：同层线的间距与短路、通孔处的违规；marker 直接标在真实版图上，数量与类型再反馈给 `FlexDRFlow` 决定下一轮策略。

## 下一步

下一页把工具真正找路径的过程走一遍：算法族、全局通过而详细失败的成因、天线比，以及一次 OpenROAD 命令行，见 [3.4.2 算法与首次跑通](02-algorithms.md)。

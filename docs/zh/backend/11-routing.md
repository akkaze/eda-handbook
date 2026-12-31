---
title: 布线
description: 在层栈与设计规则约束下把每条网画成金属：全局布线的 gcell 分配、详细布线的 track 与 via、PatternRouter 与 PathFinder 的争用消除，以及天线效应的成因与修法。
---

# 布线

前面所有步骤都还在「逻辑上」摆放东西：单元有了尺寸、有了坐标，时钟有了树。布线（routing）是第一个真正把连接变成几何的环节——每条网变成一串金属段与通孔，同时不能碰到别人的线、不能违反间距、不能把栅氧打穿。

它也是后端里最像经典算法问题的一步：给定层栈、规则与端点，找出满足约束的路径。

## 一、问题、层与容量

这一组先把布线问题本身拆开：它难在哪、分成哪两层、有哪些术语与规则、容量从哪来。

### 一句话定义，以及它为什么难

**布线问题**：在给定的金属层栈与设计规则（design rule）下，为网表里每条网找一条连通的几何路径，满足宽度、间距、通孔与面积规则，且不同网的路径互不短路。

它难在两处。第一，它是组合优化问题——把「路径选择」形式化之后，判定是否存在合法布线属于 NP 完全类。第二，规模大：一条中等设计的网表有几十万条网、千万量级的图元，规则还随层与方向变化。所以实际工具一律是「分解 + 迭代」，而不是一次求解。

### 全局与详细：先把问题拆成两层

<figure markdown>
  ![布线的四个阶段](../assets/figures/fig-routing.svg)
  <figcaption markdown="1">从引脚出发，先在 gcell 粗网格上分配通道（global routing），再在 track 上确定精确几何与 via（detailed routing），最后跑 DRC 与天线检查。红色回环是 rip-up & reroute：违例的网被拆掉重布，直到收敛。</figcaption>
</figure>

- **全局布线（global routing）**：把 core 切成 gcell，只决定每条网穿过哪些 gcell、进出哪个边。此时还不知道精确坐标，但能算出每格的用量与容量，从而做拥塞控制。它决定了详细布线有没有解。
- **详细布线（detailed routing）**：在每层的 track 网格上落具体坐标，处理间距、通孔、层间对齐与所有 DRC 规则。它才是真正「画线」的一步。

$$\mathrm{usage}(g)\le \mathrm{capacity}(g)\quad \forall g \in \text{gcells}$$

全局布线把上面这个约束尽量满足；满足不了的格子就是溢出（overflow），会在报告里标成热点。

布线真正要跑的是五步，全局与详细只是其中相邻的两步。

<figure markdown>
  ![布线的五个步骤](../assets/figures/routing/route-steps-01-five-steps.webp)
  <figcaption markdown="1">五步：布线前准备（读 DEF、工艺文件、时序约束，建立网格与资源图）→ 全局布线（在网格上规划大致路径）→ 详细布线（分配具体轨道与通孔）→ 修间距与短路（局部改道或换层）→ 布线后优化（压缩线长、修时序）。下面一行是这张图的要点：相邻两步之间都会来回迭代，实际不是单向流水线。</figcaption>
</figure>

<figure markdown>
  ![全局布线：先在网格上规划路径](../assets/figures/routing/route-steps-02-global.webp)
  <figcaption markdown="1">全局布线把芯片切成 G-cell 网格，只决定每根网线大致经过哪些格子、每格的容量占多少，不画实际金属线。它关心的是容量与拥塞：每根网线标出「已用容量 / 总容量」，超过容量的格子就是之后详细布线会失败的预警。</figcaption>
</figure>

<figure markdown>
  ![详细布线：把路径变成真实金属线](../assets/figures/routing/route-steps-03-detailed.webp)
  <figcaption markdown="1">详细布线把全局路线落成真实的几何：在具体轨道上分配线段、在换层处插入通孔、把线接到标准单元的引脚上。这一步必须遵守每一层的设计规则，所以全局布线里「看起来有路」的走法，到这一层可能完全走不通。</figcaption>
</figure>

<figure markdown>
  ![布线后检查：间距违规与修复](../assets/figures/routing/route-steps-04-post-check.webp)
  <figcaption markdown="1">布完要逐项检查：间距违例（两条线靠得太近）、短路（不同网络连到一起）、开路（本该连的没连上）。修复手段是局部改道或换层，每改一次都要重新检查受影响的区域——这也是布线很少一次收敛的原因。</figcaption>
</figure>

### 术语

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
  ![什么是网线](../assets/figures/routing/net-01-definition.webp)
  <figcaption markdown="1">一根网线 = 一个驱动端与它所有负载端共用的电气连接。左图例子里 A 驱动 B、C，算一根（net1，fanout=2）；D 驱动 FF，算一根（net2）；跨模块那段是 net3。底部写明口径：网线数按连接关系统计，与引脚数不同，同一信号的多个负载仍算同一根网线。</figcaption>
</figure>

<figure markdown>
  ![有多少网线：按 fanout 统计](../assets/figures/routing/net-02-count.webp)
  <figcaption markdown="1">网线数用 $\text{N\_net}=\text{引脚总数}-\text{驱动端重复计数}$ 算，例子里 4 个引脚、3 个连接关系，所以是 3 根网线。右侧按 fanout 统计的分布（图中数值为示例，不是实测数据）说明大多数网线只驱动一两个负载、平均 fanout 很小；而高 fanout 的少数网线最需要 Steiner 树与协商拥塞去分配资源。</figcaption>
</figure>

<figure markdown>
  ![布线区域：层、轨道与通孔](../assets/figures/routing/route-layers-01-track-via.webp)
  <figcaption markdown="1">布线发生在堆叠的金属层里：相邻层的首选方向交替（横向、纵向），每条线只能走在自己层上的轨道里，跨层必须打通孔；标准单元占用的区域在上方留出布线通道。高层线宽大、电阻低，适合长距离与全局网络，但通孔本身也是电阻与良率风险。</figcaption>
</figure>

### 一条规则有多细

设计规则远不止「线不能挨太近」。布线器要处理的规则至少有四类：

- **宽度（width）**：每层的最小线宽，以及不同用途网（时钟、电源）的推荐线宽；
- **间距（spacing）**：同层两条线的最小距离，通常随线宽升高而增大（宽线需要更宽的间距）；
- **凹口与端头（notch / end-of-line）**：同一形状上的小缺口、线端到线端的距离各有单独阈值；
- **通孔相关（via enclosure / cut spacing）**：金属必须比通孔四周多包一圈，通孔之间也要间距。

这些规则以表格形式写在 tech LEF 的分层定义里。布线器每落一段线都要查表，这也是详细布线比全局布线慢两三个数量级的原因。

### 容量的算术

一个 gcell 的布线容量不是随意给的，它由「这个格子里有几条 track、这些 track 有多少可用于信号」决定：

$$\mathrm{capacity}(g)\approx\sum_{l\in \text{layers}} \mathrm{usable\_tracks}(g,l)$$

`usable` 要去掉被电源网格（PDN）、macro 阻挡区（OBS）、以及已有布线占掉的部分。所以 PDN 铺得越粗，信号可用的容量越少——这也是 floorplan 阶段就要把 PDN 定下来的原因之一。

## 二、算法与首次跑通

这一组看工具到底怎么找路径：算法族、两层之间常见的失败、天线规则，以及一次完整的命令行。

### 算法：从迷宫到争用消除

1. **迷宫布线 / A\***：把布线网格当图，边权是距离与拥塞代价，用 A\* 找最短路。它一定能找到解（若存在），但每次只服务一条网，速度慢，多用于 repair。
2. **模式布线（pattern routing）**：预先枚举 L 形、Z 形等少数几种走法，直接选代价最小的。极快，大多数网都能这样解决，是详细布线的主力。
3. **拆线重布（rip-up & reroute）**：布不通或有违例时，把相关网拆掉重布。关键是**顺序与代价函数**——朴素版本会来回震荡。
4. **协商式拥塞消除（negotiation-based）**：PathFinder 的核心思想。第一轮允许所有网随便走、允许超额，然后逐轮提高超额边的代价，逼迫网自己让路：

$$c(e)=\bigl(b(e)+h(e)\bigr)\cdot p(e)$$

其中 $b$ 是基础代价（长度、层偏好），$h$ 是历史代价（每轮超载就累加，记住「这里曾经堵过」），$p$ 是当前占用惩罚。随着轮次增加，$h$ 把常堵的地方变得越来越贵，网就被挤到别处去。

5. **多层分配**：层数多了以后，先决定「这条网主要用哪几层」，再在层内布线，可以把一个巨大的三维问题拆成若干二维问题。

「先允许违例，再逐步消除」是这一族算法的共同哲学：与其一开始就死死守住约束导致无解，不如让解先存在、再通过代价把它推向合法。

网的处理顺序同样重要。先布时钟与关键信号，它们对线长与层位最挑剔；再布普通信号；边角上确实布不通的网留给 maze 或人工介入。顺序错了，先布的「容易网」会占掉后面关键网唯一可行的通道。

### 全局通过、详细仍失败

这是新手最困惑的一类报错：全局布线报告 overflow 为 0，详细布线却冒出一堆间距违例。原因在于两者的分辨率不同：

- 全局布线只知道「这一格还能不能再穿一条线」，不知道线具体走哪条 track，也不知道 via 要占几格；
- 详细布线必须把所有几何量化到 track 与 via 的实际尺寸，原本在粗网格里「刚好够」的通道，落地后差半个 pitch 就不合格。

对策不是继续加迭代次数，而是回到布局与 floorplan：降利用率、分散引脚、给 macro 周围留出通道。

### 天线效应

等离子刻蚀时，长金属线像一根天线收集电荷，电荷无处释放就会在栅氧上积累电压，击穿薄栅。判定用的是天线比（antenna ratio）：

$$\frac{A_{\text{metal}}}{A_{\text{gate}}}\le \text{ratio}_{\max}$$

违反时的两种修法：**跳层**（把长金属在中途换到更高层，或断开后从另一层接回，缩短「连到栅」的那一段）与**插二极管**（在栅附近放一个反偏二极管泄放电荷）。OpenROAD 用 `check_antennas` 报告超限的网，工具也能自动插入修复。

!!! note "参考项目：RustROAD 的布线，三个环各有自己的出口"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) 的 RustROAD 把上面这些算法排成三个闭环：全局布线把画布切成 gcell，按 track 给每条网分配通道，拥塞高的区域加惩罚；详细布线在通道内逐 track 搜索、用 via 换层，违例按开路、短路、间距三类分开修，修不掉的网拆线重布，直到违例清零才出环；天线是独立的外环，按金属工序序检查 $\mathrm{AR}=A_{\text{metal}}/A_{\text{gate}}\le \mathrm{CAR}$，超限就插二极管或跳层——而跳层本身可能引入新的间距违例，所以它只能是小循环，修完要回到前一个环再核一遍。
    三个环的退出条件都是「清零」，不是「跑够 N 轮」。它的文档给出的实测是布线加天线比 OpenROAD 26Q4 快 33.7×，同时注明全片 detailed routing 尚未签核认证——现阶段是块内全签核、顶层用 LEF 抽象装配。读这类数字时，括注的后半句往往比数字本身更值得记住。

<figure markdown>
  ![天线检查：几何、天线比、规则与修复](../assets/figures/routing/antenna-01-check.webp)
  <figcaption markdown="1">天线检查看的是刻蚀过程中的电荷积累，不是电路功能：连到栅的金属越长，收集的电荷越多，越容易打穿栅氧。</figcaption>
</figure>

- 判据是天线比 $\mathrm{Ratio}=A_{\text{metal}}(M1)/A_{\text{gate}}(\text{poly})$，它随工艺工序顺序逐层累加。
- 超限时 DRC 报 antenna 违例，修法是跳层（把长金属改到上层）或插反偏二极管泄放电荷。
- 修完必须重跑检查——跳层本身会改变各层的天线比。

### 在 OpenROAD 里布一遍
```tcl
# 限定信号可用层；应无 warning，若某层没有 track 定义会在这里报错
set_routing_layers -signal met1-met5

# 全局布线，最多 30 轮拥塞迭代；日志里 overflow 逐轮下降并最终收敛
global_route -congestion_iterations 30

# 详细布线，把 DRC 写进报告文件；该文件为空即代表干净
detailed_route -output_drc reports/route_drc.rpt

# 天线检查；会列出超限的 net 与所在层，本例规模下通常为空
check_antennas

# 线长汇总；可与布局阶段的 HPWL 对比，真实值一定更大
report_wire_length

```

本例只有十来条网（含端口）、5 个单元，布线在一秒内结束，`route_drc.rpt` 是空文件。真实设计的日志会长得多：全局布线报告每轮 overflow、详细布线报告迭代次数与违例分类（开路/短路/间距），最后才是整洁的 0。

小设计的布线结果也很朴素：单元挤在一两行里，大多数网只走 met1 或 met2 就接上了，通孔数量个位数，金属总长远小于 core 边长。它不能让你体会拥塞，但足以让你确认工具链是通的、报告格式是你能读的。

| 指标 | 含义 | 关注点 |
| --- | --- | --- |
| wirelength | 金属总长 | 与 HPWL 比较，通常大 1.5~3 倍 |
| via count | 通孔总数 | 影响良率与电阻，越少越好 |
| DRC count | 违例数 | 必须为 0 才能签核 |
| congestion overflow | gcell 超额量 | 收敛过程的核心曲线 |
| antenna violations | 天线比超限的网数 | 应为 0，或已由工具自动修复 |
| runtime | 运行时间 | 小设计秒级，十万单元级数小时 |

!!! note "线长为什么比 HPWL 长那么多"
    HPWL 是包围盒，假设连线走直线且不绕障碍；真实走线要在正交方向上折返、要避开阻挡、要打孔换层，还要受 track 与间距约束。两者差 1.5~3 倍是常态，差得更多通常意味着布局把相关单元摆得太散。

!!! tip "布线失败最常见的两个原因"
    一是**利用率过高**：core 里没有白空间，布线器无路可绕。二是**pin 太密**：某个 gcell 里挤了太多引脚，无论怎么拆线都出不来。对策分别是回到布局降低利用率/放大 core、以及调整 floorplan 或 macro 位置把引脚分散开。在布线阶段硬修，通常是徒劳的。

## 三、时序与拥塞信号

这一组讲布线器动手之前能看到的三个信号：slack、光晕与拥塞代价。

### slack 如何驱动布线决策

布线器并不把所有线平等对待，它拿到的全局优先级信号就是 slack。

<figure markdown>
  ![slack 是布局布线的全局优先级信号](../assets/figures/sta/slack-05-routing-priority.webp)
  <figcaption markdown="1">STA 输出的每条路径 slack 被四处消费，同一份 slack 驱动四处决策。

  - 时序报告按 slack 排序，列出最差的 N 条。
  - 布线反馈把 slack 变成网线权重 $w_e=1+\beta/\max(\varepsilon,\text{slack}_e)$，slack 越小权重越大。
  - 时序抢占判据是 $\text{slack}_{\text{crit}}+\text{margin}<\text{slack}_{\text{norm}}$，满足时关键线可以抢非关键线的资源。
  - 拆线重布按 slack 排序，先拆 slack 大的。
  </figcaption>
</figure>

同一个 slack，除了排序与权重，还会被当成回路里的反馈信号。

<figure markdown>
  ![时序反馈闭环](../assets/figures/routing/feedback-01-slack-loop.webp)
  <figcaption markdown="1">时序反馈闭环：从实际延时算出 slack，再按 slack 加权回填，迭代到全部非负。

  - 布局布线出结果后提取实际走线与单元延时，算出每条路径的 $\text{slack}=T_{\text{req}}-T_{\text{arr}}$。
  - 只要存在负 slack 的关键路径，就按 $w_e=1+\beta\cdot(1/\max(\varepsilon,\text{slack}_e))$ 提升关键网线权重，回填给布局代价 $C$ 与 A\* 的 $h(n)$。
  - 重新布局布线，直到全部非负才判定时序收敛。
  - 底注：$\beta$ 控制时序驱动强度，$\varepsilon$ 防止除零，只有负 slack 或最紧的路径才被加权。
  </figcaption>
</figure>

### 光晕：为什么要给邻近的线留空

间距不是审美问题，而是电容问题：两条线靠得越近，耦合电容越大，串扰与延迟都跟着变。

<figure markdown>
  ![光晕从哪里来](../assets/figures/routing/routing-halo-01-origin.webp)
  <figcaption markdown="1">左边是网格布线：每条线被固定在轨道上，间距由轨道决定，耦合量可算；右边是 gridless 的可变间距：线可以放在任意位置，间距 $s$ 变成一个连续变量，而耦合电容随 $1/s$ 上升——自由度越高，越要靠一个显式的惩罚项把线推开，否则优化器会把它们挤在最短路径上。</figcaption>
</figure>

<figure markdown>
  ![光晕惩罚项怎么写](../assets/figures/routing/routing-halo-02-cost-term.webp)
  <figcaption markdown="1">光晕惩罚项怎么写：在总代价里加一项随距离衰减的间距罚分。

  - 总代价里加一项：$\text{cost}(e)=w_{\text{len}}\cdot\text{length}+w_{\text{cong}}\cdot\text{congestion}+w_{\text{halo}}\cdot\text{halo}(e)$。
  - 其中 $\text{halo}(e)=\sum_i 1/\max(s_{\min},s_i)^2$，把每条邻线的间距折算成一个随距离衰减的罚分。
  - 底注给出调参的两种失败：$w_{\text{halo}}$ 太小等于没有约束，线会挤成一束；太大则布线器宁可绕远也不肯靠近，线长与拥塞一起变差。
  </figcaption>
</figure>

<figure markdown>
  ![惩罚项如何推动迭代](../assets/figures/routing/routing-halo-03-iteration.webp)
  <figcaption markdown="1">迭代过程可以量化：第 0 轮线被挤到 $s=1.0\,s_{\min}$，halo 罚分最高；第 $k$ 轮线被推开到 $s=1.8\,s_{\min}$，罚分下降但仍在微调；收敛时 $s\ge 2.5\,s_{\min}$，没有间距违例，$\sum\text{halo}(e)$ 沿迭代单调下降。终止条件写在最下面：间距违例数为零，或连续 $K$ 轮总代价变化小于阈值。</figcaption>
</figure>

### 拥塞的四层代价

拥塞不是「布线失败」的同义词，它是逐层加价的成本：先让每根线变贵，再让迭代变慢，然后吃掉时序预算，最后变成 DRC 与良率问题。

<figure markdown>
  ![拥塞的第一层影响：绕线变长](../assets/figures/routing/congestion-01-detour.webp)
  <figcaption markdown="1">热点区域的线被挤到外围：线变长、通孔变多、被迫占用更高的金属层。图中给的两组量级是线长 +20%~40%、通孔 +15%~30%，底注点明这一层的本质——拥塞不会让布线直接失败，它先让每一根线都变贵。</figcaption>
</figure>

<figure markdown>
  ![拥塞的第二层影响：迭代收敛变慢甚至失败](../assets/figures/routing/congestion-02-convergence.webp)
  <figcaption markdown="1">每轮抬高拥塞代价、迫使网线改道，直到所有节点的 $over(n)$ 归零：迭代 0 时 $over=3$，迭代 1~3 降到 $over=1$，迭代 4~6 才收敛到 0。下面的曲线画的是总溢出量沿迭代下降；拥塞越重曲线下降越慢，轮次与运行时间一起增加，超过迭代上限仍未归零就判定布线失败。</figcaption>
</figure>

<figure markdown>
  ![拥塞的第三层影响：时序预算被绕行吃掉](../assets/figures/routing/congestion-03-timing-budget.webp)
  <figcaption markdown="1">同一条关键路径：无拥塞时延迟 1.2 ns、slack 为 +0.6 ns；有拥塞时被迫绕行，延迟涨到 2.1 ns、slack 变成 −0.3 ns。时间轴上把「绕行吃掉的部分」单独标出来——拥塞不只是绕路问题，它直接把关键路径的余量消耗掉，之后只能靠时序驱动抢占去抢资源。</figcaption>
</figure>

<figure markdown>
  ![拥塞的第四层影响：DRC 与良率风险](../assets/figures/routing/congestion-04-drc-yield.webp)
  <figcaption markdown="1">空间不够时线只能挤在一起：相邻线过近导致串扰与短路风险上升（间距违例）；过孔堆叠过多带来天线效应，需要插二极管或跳层；反复跳层又让通孔数量与电阻上升。底部把这条链条写全：拥塞 → 绕线与挤压 → DRC 违例 → 修复迭代 → 面积与成本上升。</figcaption>
</figure>

## 四、协商、拆线与拓扑

这一组是算法的内核：用价格而不是禁令消除争用、什么时候硬拆、树怎么长、布完之后怎么收。

### 协商拥塞：用价格代替禁令

<figure markdown>
  ![协商拥塞：用价格代替禁令](../assets/figures/routing/negotiate-01-price.webp)
  <figcaption markdown="1">协商拥塞用价格代替禁令：每个资源只维护三个量，靠代价把线挤走。

  - 资源 $n$ 上只维护三个量：$\text{usage}(n)$ 当前被几根线占用、$\text{cap}(n)$ 容量、$\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$。
  - 代价取 $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$，其中 $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$ 累积历史代价、$p(n)=1+\gamma\cdot\text{over}(n)$ 是当前惩罚。
  - 迭代 0 允许三条线都挤在 n5（$over=3$），迭代 1~2 代价抬高、e2 自己改道，迭代 3 收敛到 $over=0$。
  - 底注是调参经验：$\mu$ 太小收敛慢，太大则过早把线推离合理区域；$\gamma$ 控制即时惩罚强度。
  </figcaption>
</figure>

<figure markdown>
  ![协商拥塞两轮收敛的例子](../assets/figures/routing/negotiate-02-example.webp)
  <figcaption markdown="1">一个 3×3 的可算例子：两轮迭代就把协商拥塞收敛到零。

  - 取 $\text{cap}=1$、$b=1$、$\mu=0.5$、$\gamma=1$，按优先级 e3→e2→e1 布线。
  - 迭代 0 允许冲突，e2 被放进 n5，$over=1$ 未收敛。
  - 于是 $h(n5)=0+0.5\times1=0.5$、$p(n5)=1+1\times1=2$、$\text{cost}(n5)=(1+0.5)\times2=3$，迭代 1 里 e2 绕行，$over=0$。
  - 底注一句话：协商没有禁止 e2 走 n5，只把价格从 1 抬到 3，让 e2 自己算账改道。
  </figcaption>
</figure>

把协商拥塞写成流程图，就是 PathFinder 那一套。

<figure markdown>
  ![布线协商拥塞（PathFinder）](../assets/figures/routing/negotiate-03-pathfinder-flow.webp)
  <figcaption markdown="1">PathFinder 的协商拥塞流程：初始化、跑 A\*、统计溢出，不收敛就加价再跑一轮。

  - 初始化 $h(n)=0$、$p(n)=1$、$\text{usage}(n)=0$。
  - 对每根网线跑 A\*，代价 $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$；统计 $\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$。
  - 全部归零即布线成功，否则更新历史与当前代价 $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$、$p(n)=1+\gamma\cdot\text{over}(n)$ 后进入下一轮，直到收敛或达到迭代上限。
  - 底部把四个符号的口径固定下来：$b$ 基础代价、$h$ 历史拥塞、$p$ 当前惩罚、$u$ 使用量、$c$ 容量。
  </figcaption>
</figure>

### 拆线重布与抢占：什么时候硬拆

协商是「等下一轮让线自己改道」；当关键线根本无路可走时，必须当场拆掉阻挡它的线。

<figure markdown>
  ![拆线重布：直接腾资源](../assets/figures/routing/ripup-01-overview.webp)
  <figcaption markdown="1">拆线重布的四步流程，以及与协商拥塞的对照。

  - 某根关键线找不到路径 → 比较关键度 $\text{priority}(e)=1/\max(\varepsilon,\text{slack}_e)$（slack 越小越关键、越晚被拆）。
  - 拆掉不关键的阻挡线 $e_b$、把它重新入队。
  - 级联处理（$e_b$ 改道可能挤掉 $e_d$），用重试上限 $N_{\text{cap}}$ 保证终止。
  - 顶部的对照很重要：协商是软的、全局的、跨轮次的；拆线重布是硬的、局部的、即时的。
  </figcaption>
</figure>

<figure markdown>
  ![拆线重布的例子](../assets/figures/routing/ripup-02-example.webp)
  <figcaption markdown="1">关键线 e3 的两条候选路径都被占满（e1 占 n5、e2 占 n8），A\* 找不到合法路径。比较关键度：e3 slack −0.5 ns、e2 +1.0 ns、e1 +2.0 ns，于是拆掉最不关键的 e1，让 e3 走 n5、e1 重新入队；若 e1 重布后又被占，继续拆 slack 更大的线，重试次数加一，超过 $N_{\text{cap}}$（如 50）就标记失败。</figcaption>
</figure>

<figure markdown>
  ![时序驱动抢占的例子](../assets/figures/routing/preempt-01-example.webp)
  <figcaption markdown="1">时序驱动抢占：一条判据加两种情形，底注纠正一个常见误解。

  - 抢占的判据是 $\text{slack}(e_{\text{crit}})+\text{margin}<\text{slack}(e_{\text{norm}})$，例子里 margin 取 0.2 ns。
  - 情形一：关键线 e3 的 slack 为 −0.8 ns、非关键线 e2 为 +1.5 ns，$-0.8+0.2=-0.6<1.5$ 成立，e3 保留 n5，e2 不得抢占。
  - 情形二：e3 虽不违例但已经很紧，$0.1+0.2=0.3<2.0$ 同样成立，于是拆 e2 让 e3 保住短路径。
  - 底注纠正一个常见误解：抢占保护的是已经违例（或即将违例）的关键线，不是让非关键线去抢它。
  </figcaption>
</figure>

单根网线的完整搜索过程可以画成一条判定链。

<figure markdown>
  ![A\* 单网搜索与拆线重布](../assets/figures/routing/ripup-03-astar-flow.webp)
  <figcaption markdown="1">单根网线的完整搜索过程：A\* 找路，找不到就拆线重布。

  - 待布网线先由多引脚折成 Steiner 树拓扑，再对每条树边跑 A\*：$f(n)=g(n)+h(n)$，$h(n)$ 取曼哈顿距离作为下界。
  - 找到路径就 $\text{usage}(n)$ 加一并继续；找不到就启动拆线重布——拆掉阻挡它的非关键网线，把它们放回搜索队列，重试次数受 $N_{\text{cap}}$ 限制。
  - 左下角的 Gridless 扩展说明无网格布线时还要给候选拐点加间距光晕项 $\text{cost}(n)=\text{cost}_{\text{base}}(n)+\lambda_{\text{halo}}\cdot\text{overlap}(\text{halo}_n)$。
  </figcaption>
</figure>

### Steiner 树与 A\*：先定拓扑，再定路径

一根多引脚网线要同时解决两个问题：连成什么形状（拓扑），以及每条边具体走哪些格点（路径）。

<figure markdown>
  ![Steiner 树与 A\*：两层分工](../assets/figures/routing/steiner-01-division.webp)
  <figcaption markdown="1">Steiner 树与 A\* 的两层分工：左侧管拓扑骨架，右侧管具体走线。

  - 左侧 Steiner 树管拓扑骨架：输入是所有引脚坐标，输出是一棵树与若干树边，度量是曼哈顿距离 / HPWL。
  - 右侧 A\* 管具体走线：输入是一条树边的两个端点、资源图与代价函数，输出是这条边的实际路径，度量是容量、拥塞、延时、光晕。
  - 两个「只用一种不行」的理由写得很清楚：只用 A\* 要跑 $O(n^2)$ 次两两搜索、彼此不协调、容易重复占用资源；只用 Steiner 树是在理想几何空间里算，不知道容量与拥塞，只能说应该连、不能说能连。
  - 底注：树边是两者的接口。
  </figcaption>
</figure>

<figure markdown>
  ![先树后路：树是 A\* 的输入](../assets/figures/routing/steiner-02-flow.webp)
  <figcaption markdown="1">三步流程：先构建 Steiner 树（输入引脚坐标，输出 $n-1$ 条树边）；再对每条树边运行 A\*（输入端点、资源图与 $\text{cost}(n)$，输出实际路径）；最后合并路径并更新 $\text{usage}(n)$——共享的 Steiner 点处去重，资源占用只计一次。底注：A\* 的端点来自 Steiner 树，A\* 的代价函数来自布线器的拥塞与时序模型。</figcaption>
</figure>

<figure markdown>
  ![树与 A\* 如何互相影响](../assets/figures/routing/steiner-03-interplay.webp)
  <figcaption markdown="1">树 → A\*：树边越短、越接近可布路径，A\* 搜索空间越小；共享主干的位置决定哪些资源会被重复占用，影响拥塞分布；树长越接近理论下界，A\* 需要绕行的余地越大。A\* → 树：某条树边反复失败说明该拓扑在资源图上不可行，可以重建树、改共享主干位置、调整树边顺序，并用更新后的拥塞信息 $h(n)$、$p(n)$ 在下一轮按拥塞加权建树。两层迭代就这样交替进行。</figcaption>
</figure>

<figure markdown>
  ![同一根网线：树定拓扑，A\* 定走线](../assets/figures/routing/steiner-04-example.webp)
  <figcaption markdown="1">四引脚网线走一遍：先把 p1~p4 连成一棵以 Steiner 点 S(3,2) 为中心的树；再逐边跑 A\*，遇到障碍就绕（右下角的 p4 分支被障碍顶开）；最后合并路径、在 S 处去重，容量只计一次。底注解释一个细节：A\* 的启发函数仍用曼哈顿距离，与 Steiner 树的度量一致，从而保证可采纳性（admissible）。</figcaption>
</figure>

### 布线后优化：压缩线长与修时序

线全部布通不等于结束，最后还有一轮不改拓扑的收尾优化。

<figure markdown>
  ![布线后优化：时序与线长](../assets/figures/routing/route-opt-01-post-route.webp)
  <figcaption markdown="1">四类动作：压缩线长（把多余的绕行拉直）、时序修复（对关键路径改道或插缓冲）、线长压缩带来的附带收益（绕行减少，走容与功耗一起下降）、电迁移修复（对电流密度超限的线加宽或换到更高层）。底注提醒：每一次改动之后都要重新检查间距、短路与开路，优化不能以引入新违例为代价。</figcaption>
</figure>

## 下一步

线画完了，`route_drc.rpt` 为空，时序也重新报了一遍。但这只是「过程中的估算」：布线器用的是简化 RC 模型，DRC 只查了它自己关心的一部分规则。真正的结论要由独立的签核流程给出，见 [3.5 签核与交付](12-signoff.md)。

---
title: "布线：算法与首次跑通"
description: "从迷宫与模式布线到 rip-up 与 PathFinder 的协商式代价，天线的判据与两种修法，以及 OpenROAD 里 global_route、detailed_route 到 check_antennas 的一次跑通。"
---

# 布线：算法与首次跑通

这一页看工具到底怎么找路径：算法族、两层之间常见的失败、天线规则，以及一次完整的命令行。

## 算法：从迷宫到争用消除

1. **迷宫布线 / A\***：把布线网格当图，边权是距离与拥塞代价，用 A\*（A-star，带启发式估计的最短路搜索，优先扩展最可能接近终点的节点）找最短路。它一定能找到解（若存在），但每次只服务一条网，速度慢，多用于 repair。
2. **模式布线（pattern routing）**：预先枚举 L 形、Z 形等少数几种走法，直接选代价最小的。极快，大多数网都能这样解决，是详细布线的主力。
3. **拆线重布（rip-up & reroute）**：布不通或有违例时，把相关网拆掉重布。关键是**顺序与代价函数**——朴素版本会来回震荡。
4. **协商式拥塞消除（negotiation-based）**：PathFinder（最早的协商式布线算法，靠逐轮抬高的历史代价逼网线自己让路）的核心思想。第一轮允许所有网随便走、允许超额，然后逐轮提高超额边的代价，逼迫网自己让路：

$$c(e)=\bigl(b(e)+h(e)\bigr)\cdot p(e)$$

其中 $b$ 是基础代价（长度、层偏好），$h$ 是历史代价（每轮超载就累加，记住「这里曾经堵过」），$p$ 是当前占用惩罚。随着轮次增加，$h$ 把常堵的地方变得越来越贵，网就被挤到别处去。

5. **多层分配**：层数多了以后，先决定「这条网主要用哪几层」，再在层内布线，可以把一个巨大的三维问题拆成若干二维问题。

「先允许违例，再逐步消除」是这一族算法的共同哲学：与其一开始就死死守住约束导致无解，不如让解先存在、再通过代价把它推向合法。

### 代价函数：把 DRC 折进搜索

上面所有算法最后都要给候选边打分。TritonRoute 的做法是给每条网格边一个三加一的代价，让设计规则在搜索时就生效，而不是布完再检查。

<figure markdown>
  ![TritonRoute：GCell 网格与三分量代价](../../assets/figures/routing/tritonroute-03-cost.webp)
  <figcaption markdown="1">金属轨道离散成 3D 网格节点，边代价 $=\text{base}+\text{DRC}+\text{Shape}+\text{Marker}$。</figcaption>
</figure>

- **网格**：GCell（grid cell，把 core 切成的方格，布线资源以格为单位统计）取 15×15 个 M1 轨道间距；一条线穿过 gcell 边界算 2 个 boundary pin，一个轨道需求是 1 个 boundary pin。
- **节点**：`FlexGridGraph` 是 3D 网格，节点 `(xIdx, yIdx, zIdx)`——x / y 是轨道索引、z 是金属层；平面边 E/W/N/S，通孔边 U/D。
- **代价**：$\text{edgeCost}=\text{base}+\text{DRC}+\text{Shape}+\text{Marker}$。`DRCCost` 把已有金属形状按 min-spacing 膨胀后与轨道网格求交，`ShapeCost` 防止与已布金属重叠，`MarkerCost` 引导搜索避开历史违例 marker。
- **Pin Access**：物理引脚要先落到网格——`dbMPin` 给引脚几何，`frAccessPoint` 给「坐标 + 金属层 + 允许方向 W/E/N/S/U/D」，`FlexGCWorker` 再验证平面延伸 2× 线宽与通孔 `enclosure`；访问点组合用动态规划选，最小化引脚违规。
- **A\* 与重建**：优先队列 `wavefront` 存 `pathCost + estimateCost` 与回溯方向；回溯时 z 相同走 `drPathSeg` 平面段、z 不同走 `drVia` 通孔。
- 一句话：DRC 规则以数值代价的形式进入搜索，而不是事后检查。

网的处理顺序同样重要。先布时钟与关键信号，它们对线长与层位最挑剔；再布普通信号；边角上确实布不通的网留给 maze 或人工介入。顺序错了，先布的「容易网」会占掉后面关键网唯一可行的通道。

## 全局通过、详细仍失败

这是新手最困惑的一类报错：全局布线报告 overflow 为 0，详细布线却冒出一堆间距违例。原因在于两者的分辨率不同：

- 全局布线只知道「这一格还能不能再穿一条线」，不知道线具体走哪条 track，也不知道 via 要占几格；
- 详细布线必须把所有几何量化到 track 与 via 的实际尺寸，原本在粗网格里「刚好够」的通道，落地后差半个 pitch 就不合格。

对策不是继续加迭代次数，而是回到布局与 floorplan：降利用率、分散引脚、给 macro 周围留出通道。

## 天线效应

等离子刻蚀时，长金属线像一根天线收集电荷，电荷无处释放就会在栅氧上积累电压，击穿薄栅。判定用的是天线比（antenna ratio）：

$$\frac{A_{\text{metal}}}{A_{\text{gate}}}\le \text{ratio}_{\max}$$

违反时的两种修法：**跳层**（把长金属在中途换到更高层，或断开后从另一层接回，缩短「连到栅」的那一段）与**插二极管**（在栅附近放一个反偏二极管泄放电荷）。OpenROAD 用 `check_antennas` 报告超限的网，工具也能自动插入修复。

!!! note "参考项目：RustROAD 的布线，三个环各有自己的出口"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) 的 RustROAD 把上面这些算法排成三个闭环：全局布线把画布切成 gcell，按 track 给每条网分配通道，拥塞高的区域加惩罚；详细布线在通道内逐 track 搜索、用 via 换层，违例按开路、短路、间距三类分开修，修不掉的网拆线重布，直到违例清零才出环；天线是独立的外环，按金属工序序检查 $\mathrm{AR}=A_{\text{metal}}/A_{\text{gate}}\le \mathrm{CAR}$，超限就插二极管或跳层——而跳层本身可能引入新的间距违例，所以它只能是小循环，修完要回到前一个环再核一遍。
    三个环的退出条件都是「清零」，不是「跑够 N 轮」。它的文档给出的实测是布线加天线比 OpenROAD 26Q4 快 33.7×，同时注明全片 detailed routing 尚未签核认证——现阶段是块内全签核、顶层用 LEF 抽象装配。读这类数字时，括注的后半句往往比数字本身更值得记住。

<figure markdown>
  ![天线检查：几何、天线比、规则与修复](../../assets/figures/routing/antenna-01-check.webp)
  <figcaption markdown="1">天线检查看的是刻蚀过程中的电荷积累，不是电路功能：连到栅的金属越长，收集的电荷越多，越容易打穿栅氧。</figcaption>
</figure>

- 判据是天线比 $\mathrm{Ratio}=A_{\text{metal}}(M1)/A_{\text{gate}}(\text{poly})$，它随工艺工序顺序逐层累加。
- 超限时 DRC 报 antenna 违例，修法是跳层（把长金属改到上层）或插反偏二极管泄放电荷。
- 修完必须重跑检查——跳层本身会改变各层的天线比。

## 在 OpenROAD 里布一遍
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

## 下一步

算法要拿到信号才知道往哪儿用力：slack、光晕与拥塞代价就是那三组输入，见 [3.4.3 时序与拥塞信号](03-congestion.md)。

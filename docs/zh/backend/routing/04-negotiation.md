---
title: "布线：协商、拆线与拓扑"
description: "用价格代替禁令的协商拥塞、拆线与抢占的时机、Steiner 树与 A* 的拓扑选择，以及布线后压缩线长与修时序。"
---

# 布线：协商、拆线与拓扑

这一页是算法的内核：用价格而不是禁令消除争用、什么时候硬拆、树怎么长、布完之后怎么收。

## 协商拥塞：用价格代替禁令

<figure markdown>
  ![协商拥塞：用价格代替禁令](../../assets/figures/routing/negotiate-01-price.webp)
  <figcaption markdown="1">协商拥塞用价格代替禁令：每个资源只维护三个量，靠代价把线挤走。</figcaption>
</figure>

- 资源 $n$ 上只维护三个量：$\text{usage}(n)$ 当前被几根线占用、$\text{cap}(n)$ 容量、$\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$。
- 代价取 $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$，其中 $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$ 累积历史代价、$p(n)=1+\gamma\cdot\text{over}(n)$ 是当前惩罚。
- 迭代 0 允许三条线都挤在 n5（$over=3$），迭代 1~2 代价抬高、e2 自己改道，迭代 3 收敛到 $over=0$。
- 底注是调参经验：$\mu$ 太小收敛慢，太大则过早把线推离合理区域；$\gamma$ 控制即时惩罚强度。

<figure markdown>
  ![协商拥塞两轮收敛的例子](../../assets/figures/routing/negotiate-02-example.webp)
  <figcaption markdown="1">一个 3×3 的可算例子：两轮迭代就把协商拥塞收敛到零。</figcaption>
</figure>

- 取 $\text{cap}=1$、$b=1$、$\mu=0.5$、$\gamma=1$，按优先级 e3→e2→e1 布线。
- 迭代 0 允许冲突，e2 被放进 n5，$over=1$ 未收敛。
- 于是 $h(n5)=0+0.5\times1=0.5$、$p(n5)=1+1\times1=2$、$\text{cost}(n5)=(1+0.5)\times2=3$，迭代 1 里 e2 绕行，$over=0$。
- 底注一句话：协商没有禁止 e2 走 n5，只把价格从 1 抬到 3，让 e2 自己算账改道。

把协商拥塞写成流程图，就是 PathFinder 那一套。

<figure markdown>
  ![布线协商拥塞（PathFinder）](../../assets/figures/routing/negotiate-03-pathfinder-flow.webp)
  <figcaption markdown="1">PathFinder 的协商拥塞流程：初始化、跑 A\*、统计溢出，不收敛就加价再跑一轮。</figcaption>
</figure>

- 初始化 $h(n)=0$、$p(n)=1$、$\text{usage}(n)=0$。
- 对每根网线跑 A\*（A-star，带启发式的最短路搜索），代价 $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$；统计 $\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$。
- 全部归零即布线成功，否则更新历史与当前代价 $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$、$p(n)=1+\gamma\cdot\text{over}(n)$ 后进入下一轮，直到收敛或达到迭代上限。
- 底部把四个符号的口径固定下来：$b$ 基础代价、$h$ 历史拥塞、$p$ 当前惩罚、$u$ 使用量、$c$ 容量。

## 拆线重布与抢占：什么时候硬拆

协商是「等下一轮让线自己改道」；当关键线根本无路可走时，必须当场拆掉阻挡它的线。

<figure markdown>
  ![拆线重布：直接腾资源](../../assets/figures/routing/ripup-01-overview.webp)
  <figcaption markdown="1">拆线重布的四步流程，以及与协商拥塞的对照。</figcaption>
</figure>

- 某根关键线找不到路径 → 比较关键度 $\text{priority}(e)=1/\max(\varepsilon,\text{slack}_e)$（slack 越小越关键、越晚被拆）。
- 拆掉不关键的阻挡线 $e_b$、把它重新入队。
- 级联处理（$e_b$ 改道可能挤掉 $e_d$），用重试上限 $N_{\text{cap}}$ 保证终止。
- 顶部的对照很重要：协商是软的、全局的、跨轮次的；拆线重布是硬的、局部的、即时的。

<figure markdown>
  ![拆线重布的例子](../../assets/figures/routing/ripup-02-example.webp)
  <figcaption markdown="1">关键线 e3 的两条候选路径都被占满（e1 占 n5、e2 占 n8），A\* 找不到合法路径。</figcaption>
</figure>

- 比较关键度：e3 slack −0.5 ns、e2 +1.0 ns、e1 +2.0 ns，于是拆掉最不关键的 e1，让 e3 走 n5、e1 重新入队；若 e1 重布后又被占，继续拆 slack 更大的线，重试次数加一，超过 $N_{\text{cap}}$（如 50）就标记失败。

<figure markdown>
  ![时序驱动抢占的例子](../../assets/figures/routing/preempt-01-example.webp)
  <figcaption markdown="1">时序驱动抢占：一条判据加两种情形，底注纠正一个常见误解。</figcaption>
</figure>

- 抢占的判据是 $\text{slack}(e_{\text{crit}})+\text{margin}<\text{slack}(e_{\text{norm}})$，例子里 margin 取 0.2 ns。
- 情形一：关键线 e3 的 slack 为 −0.8 ns、非关键线 e2 为 +1.5 ns，$-0.8+0.2=-0.6<1.5$ 成立，e3 保留 n5，e2 不得抢占。
- 情形二：e3 虽不违例但已经很紧，$0.1+0.2=0.3<2.0$ 同样成立，于是拆 e2 让 e3 保住短路径。
- 底注纠正一个常见误解：抢占保护的是已经违例（或即将违例）的关键线，不是让非关键线去抢它。

单根网线的完整搜索过程可以画成一条判定链。

<figure markdown>
  ![A\* 单网搜索与拆线重布](../../assets/figures/routing/ripup-03-astar-flow.webp)
  <figcaption markdown="1">单根网线的完整搜索过程：A\* 找路，找不到就拆线重布。</figcaption>
</figure>

- 待布网线先由多引脚折成 Steiner 树（Steiner tree，允许在引脚之外插入分支点、使总线长最短的连线树）拓扑，再对每条树边跑 A\*：$f(n)=g(n)+h(n)$，$h(n)$ 取曼哈顿距离作为下界。
- 找到路径就 $\text{usage}(n)$ 加一并继续；找不到就启动拆线重布——拆掉阻挡它的非关键网线，把它们放回搜索队列，重试次数受 $N_{\text{cap}}$ 限制。
- 左下角的 Gridless 扩展说明无网格布线时还要给候选拐点加间距光晕项 $\text{cost}(n)=\text{cost}_{\text{base}}(n)+\lambda_{\text{halo}}\cdot\text{overlap}(\text{halo}_n)$。

## Steiner 树与 A\*：先定拓扑，再定路径

一根多引脚网线要同时解决两个问题：连成什么形状（拓扑），以及每条边具体走哪些格点（路径）。

<figure markdown>
  ![Steiner 树与 A\*：两层分工](../../assets/figures/routing/steiner-01-division.webp)
  <figcaption markdown="1">Steiner 树与 A\* 的两层分工：左侧管拓扑骨架，右侧管具体走线。</figcaption>
</figure>

- 左侧 Steiner 树管拓扑骨架：输入是所有引脚坐标，输出是一棵树与若干树边，度量是曼哈顿距离 / HPWL（half-perimeter wirelength，圈住所有引脚的最小矩形周长的一半，用作线长下界）。
- 右侧 A\* 管具体走线：输入是一条树边的两个端点、资源图与代价函数，输出是这条边的实际路径，度量是容量、拥塞、延时、光晕。
- 两个「只用一种不行」的理由写得很清楚：只用 A\* 要跑 $O(n^2)$ 次两两搜索、彼此不协调、容易重复占用资源；只用 Steiner 树是在理想几何空间里算，不知道容量与拥塞，只能说应该连、不能说能连。
- 底注：树边是两者的接口。

<figure markdown>
  ![先树后路：树是 A\* 的输入](../../assets/figures/routing/steiner-02-flow.webp)
  <figcaption markdown="1">三步流程</figcaption>
</figure>

- 先构建 Steiner 树（输入引脚坐标，输出 $n-1$ 条树边）；再对每条树边运行 A\*（输入端点、资源图与 $\text{cost}(n)$，输出实际路径）；最后合并路径并更新 $\text{usage}(n)$——共享的 Steiner 点处去重，资源占用只计一次。

- 底注：A\* 的端点来自 Steiner 树，A\* 的代价函数来自布线器的拥塞与时序模型。

<figure markdown>
  ![树与 A\* 如何互相影响](../../assets/figures/routing/steiner-03-interplay.webp)
  <figcaption markdown="1">树 → A\*：树边越短、越接近可布路径，A\* 搜索空间越小；共享主干的位置决定哪些资源会被重复占用，影响拥塞分布；树长越接近理论下界，A\* 需要绕行的余地越大。</figcaption>
</figure>

- A\* → 树：某条树边反复失败说明该拓扑在资源图上不可行，可以重建树、改共享主干位置、调整树边顺序，并用更新后的拥塞信息 $h(n)$、$p(n)$ 在下一轮按拥塞加权建树。
- 两层迭代就这样交替进行。

<figure markdown>
  ![同一根网线：树定拓扑，A\* 定走线](../../assets/figures/routing/steiner-04-example.webp)
  <figcaption markdown="1">四引脚网线走一遍</figcaption>
</figure>

- 先把 p1~p4 连成一棵以 Steiner 点 S(3,2) 为中心的树；再逐边跑 A\*，遇到障碍就绕（右下角的 p4 分支被障碍顶开）；最后合并路径、在 S 处去重，容量只计一次。

- 底注解释一个细节：A\* 的启发函数仍用曼哈顿距离，与 Steiner 树的度量一致，从而保证可采纳性（admissible）。

## 布线后优化：压缩线长与修时序

线全部布通不等于结束，最后还有一轮不改拓扑的收尾优化。

<figure markdown>
  ![布线后优化：时序与线长](../../assets/figures/routing/route-opt-01-post-route.webp)
  <figcaption markdown="1">四类动作</figcaption>
</figure>

- 压缩线长（把多余的绕行拉直）、时序修复（对关键路径改道或插缓冲）、线长压缩带来的附带收益（绕行减少，走容与功耗一起下降）、电迁移修复（对电流密度超限的线加宽或换到更高层）。

- 底注提醒：每一次改动之后都要重新检查间距、短路与开路，优化不能以引入新违例为代价。

## 控制器与工作者：闭环怎么转

协商、拆线、A\* 都是局部机制，真正把它们串起来的是一条反馈闭环：DRV（design rule violation，布线后仍留在版图上的几何违例）的数量与类型决定下一轮怎么跑。

<figure markdown>
  ![控制器-工作者与状态机反馈闭环](../../assets/figures/routing/tritonroute-02-feedback-loop.webp)
  <figcaption markdown="1">`FlexDR` 决定策略、`FlexDRWorker` 执行、`FlexGCWorker` 用 DRV 结果驱动下一轮状态。</figcaption>
</figure>

- **控制器层**：`TritonRoute` 是入口与 Tcl API（`initDesign` → `initGuide` → `pa` → `ta` → `dr`），`FlexDR` 负责 tile 生成、并行 worker 与迭代控制。
- **状态机**：`FlexDRFlow` 四态——OPTIMIZATION（全量 ripup）、STUBBORN（只看 NEARDRC，1×1 GCell）、GUIDES（2×2 GCell，长线优先出 guide）、SKIP（参数没变就跳过这一轮）。
- **工作者层**：`FlexGridGraph` 上跑 3D 网格 A\*，节点代价含 `fixedShapeCost` / `routeShapeCost` / `markerCost` / `viaCost` / `wrong-way`。
- **反馈**：`FlexGCWorker` 在真实版图上验 DRC，按 DRV 数量升档或降档——无进展且参数未变就跳到 SKIP，DRV 低于阈值才放宽参数。

## 下一步

线画完了，`route_drc.rpt` 为空，时序也重新报了一遍。但这只是「过程中的估算」：布线器用的是简化 RC 模型，DRC 只查了它自己关心的一部分规则。真正的结论要由独立的签核流程给出，见 [3.5 签核与交付](../signoff/01-two-stages.md)。

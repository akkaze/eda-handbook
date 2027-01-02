---
title: "时钟树：从理想时钟到 STA"
description: "真实时钟为什么有延迟与偏差、CTS 在压哪些数字，以及 STA 怎么把电路看成一只有向图、setup 与 hold 为什么方向相反、OCV 与 CPPR 加在哪。"
---

# 时钟树：从理想时钟到 STA

时钟是整块芯片里唯一必须「几乎同时」到达所有地方的信号。综合刚结束时，工具假装它做到了：零延迟、零偏差。真实硅片上时钟也要走金属、过缓冲器，于是有了延迟与延迟差。

这一节先讲时钟树综合（CTS，clock tree synthesis，把一路时钟分发成能到达所有触发器的树，并控制各分支到达时间之差）要把哪些数字压下去，再用同一套数字讲清楚时序分析（STA，static timing analysis，不跑仿真、只沿路径累加延迟来判断时序）在算什么。

## 从理想时钟到真实时钟

布局之后，`clk` 端口到每个触发器 `CK` 引脚之间还只是逻辑连接。CTS 要做的事，就是把它变成一棵真实的树：

<figure markdown>
  ![时钟树结构](../../assets/figures/fig-clock-tree.svg)
  <figcaption markdown="1">树根是时钟端口，三级 buffer 展开成分支，叶子是每个触发器的 CK 引脚。</figcaption>
</figure>

- 右侧两个定义要分清：skew 是叶子之间到达时间的差，latency（insertion delay）是根到叶的绝对延迟。

$$\mathrm{skew}=\max_{i}\,t_{\text{leaf},i}-\min_{i}\,t_{\text{leaf},i},\qquad
\mathrm{latency}=\overline{t_{\text{leaf}}}-t_{\text{root}}$$

- **latency（插入延迟）**：时钟从端口走到叶子的绝对时间。它不影响触发器之间能不能对上，但影响芯片与外部世界接口的时序。
- **skew（偏差）**：叶子之间到达时间的差。它直接影响 setup 与 hold——早到的时钟沿会吃掉数据路径的时间。

CTS 之前 STA 用理想时钟（ideal clock）模型，此后切换到传播时钟（propagated clock）：工具真的沿着这棵树累加延迟。这个模式切换是后端里最容易被忽略的一处，很多「CTS 后时序突然变差」的报告只是从理想假设切换到了真实网络。

## CTS 在优化什么

CTS 的目标可以写成一串带约束的最优化：把 skew 压进目标（通常要求远小于时钟周期的 5%），同时让 latency 可控、功耗与面积不失控。手段有五种：

1. **平衡树结构**：H-tree 或平衡缓冲树，让根到每个叶子的级数与线长接近，从而延迟接近；
2. **缓冲器尺寸选择**：分支扇出大的地方用强驱动 buffer，叶子附近用弱 buffer，减少过冲与功耗；
3. **NDR（non-default rule）**：时钟线用更宽的线、双倍间距，降低电阻与串扰，代价是占用更多布线资源；
4. **时钟门控检查**：`clock gating` 单元必须放在树上的正确位置，且不能引入额外 skew；
5. **叶子负载均衡**：把扇出过大的节点拆开，避免某一条支路被拖慢。

| 指标 | 含义 | 典型要求 |
| --- | --- | --- |
| skew | 叶间最大到达差 | 远小于周期，常见目标为周期的 3%~5% |
| insertion delay | 根到叶的平均延迟 | 越小越好，且各分支接近 |
| transition | 时钟沿的上升/下降时间 | 不超过库给出的 max_transition |
| clock buffer 数 | 树上插入的缓冲器实例数 | 受面积与功耗预算约束 |
| clock power | 时钟网络动态功耗 | 常占全芯片动态功耗的 20%~40% |

时钟树是整块芯片翻转最频繁的网络，它的功耗占比天然偏高，所以 CTS 从来不是「把 skew 压到零」的单目标问题。

真实工具（TritonCTS）把这件工作拆成五步：建表、聚类、造树、物化、收尾。

<figure markdown>
  ![TritonCTS 的五个步骤](../../assets/figures/clock/clock-tree-05-tritoncts-steps.webp)
  <figcaption markdown="1">从 sink 聚类到递归广义 H 树，用查找表替代递归中的精确 STA。</figcaption>
</figure>

- **① 特征化**：扫描（slew, load）组合（slew 即转换时间，边沿从低摆到高或从高摆到低所需的时间）、调用 OpenSTA 测每条线段，写进查找表 `key = (length, load, slew)`
- `CtsOptions` 控制 `sink_clustering_size`、`max_diameter`、`slew_steps` 与 `cap_steps`。
- **② sink 聚类**：贪心匹配邻近 sink，在簇中心插 leaf buffer，用 `ClockSubNet` 连起来。
- **③ 递归广义 H 树**：递归二分区域，每段查 `TechChar` 估 delay / slew（不再跑精确 STA），`legalizeOneBuffer()` 把坐标合法化（吸附到最近的合法 row 与 site）。
- **④ 物化**：`writeDataToDb()` 一次性写库——`ClockInst → dbInst`、`ClockSubNet → dbNet`，再连接 `dbITerm`。
- **⑤ 延迟平衡与修复**：`LatencyBalancer` 按 STA 实测到达时间插延迟缓冲器，`repairClockNets` 修 slew / cap 违规。

所以构建期只写逻辑坐标，物化是一次性事务；延迟平衡再用实测值补偿查表的估算偏差。两个世界的对照说得更清楚：

<figure markdown>
  ![逻辑时钟树如何落到 OpenDB](../../assets/figures/clock/clock-tree-06-tritoncts-db.webp)
  <figcaption markdown="1">逻辑对象在物化时变成物理对象。</figcaption>
</figure>

- 构建期只操作 `ClockInst` 与 `ClockSubNet`，都还是临时对象。
- `writeDataToDb` 一次性把它们变成为 `dbInst` / `dbNet` / `dbITerm` / `dbWire`。

- **逻辑世界（构建期）**：`Clock` 是顶层容器，`ClockInst` 带 `isClockBuffer()` / `getOutputCap()` 与理想坐标 `x, y`，`ClockSubNet` 记 `driver → sinks`——全是临时对象。
- **`TechChar` 电气查找表**：`key = (length, load, slew)`、`value = WireSegment(delay, slew, power)`，靠 on-the-fly 扫描生成，供 H 树构建常数时间查询。
- **物理世界（OpenDB）**：`dbInst` 是缓冲器实例（`getMaster()` / `getLocation()` / `getOrient()`），`dbNet` 是时钟网，`dbITerm` 是引脚连接（`getMTerm()` / `connect`），`dbWire` 是编码后的布线几何（需 `Decoder`）。
- `getInstObj()` 在物化之后才回指 `dbInst`——物化前调用拿不到物理对象。

## STA：把电路看成有向图

时序分析的模型极其简单：把每个单元与每段连线看成有向边，边上带延迟；沿路径从起点累加就是到达时间（arrival）。每个终点还有一个允许的最晚时间（required），两者相减就是 slack。

<figure markdown>
  ![一条时序路径](../../assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">launch 时钟把数据从 FF1 打出去，经过组合逻辑，在下一个时钟沿被 FF2 采样。</figcaption>
</figure>

- 路径上四项延迟都要算进去：Tclk2q、Tlogic、两端时钟的到达差 Tskew，以及 FF2 的 setup 要求。

$$\mathrm{slack}=\mathrm{required}-\mathrm{arrival},\qquad
\mathrm{required}=T_{\text{period}}+T_{\text{skew}}-T_{\text{setup}}$$

slack 为负就是违例。整条路径上 slack 最小的那条叫关键路径（critical path），所有优化工具都盯着它。`report_checks` 打印的就是某条路径的 arrival、required 与 slack 三元组，外加每一级的增量延迟。

工具内部把这张图存成顶点表、边表，外加每个顶点上的一串路径标签。

<figure markdown>
  ![时序图与路径标签：顶点、边、Tag、Path](../../assets/figures/sta/sta-12-graph-tag-path.webp)
  <figcaption markdown="1">上半是图的结构，下半是一个顶点上如何并存多条路径。</figcaption>
</figure>

- **顶点与边**：`Graph` 持 `vertices` 与 `edges`
- 每个引脚一个顶点，双向引脚拆成输入与输出两个
- 门的边是 cell arc（单元弧，一个输入到输出的延迟关系）、连线的边是 net arc（线网弧，一段连线上的延迟），边上挂 `TimingArcSet` → `TimingArc`（`from_rf` / `to_rf` / `sense`），buffer 正边、inverter 负边、mux 只认被选中的那条。
- **路径标签**：同一顶点上可以并存多条到达时间，用 `Tag` 区分；`Tag` 是 `scene`（一个 corner 配一个 mode 组成的分析视图）+ `clock` + `rf`（rise/fall，上升沿或下降沿）+ `min/max` 四元组，同一四元组全局唯一，所以每个 Tag 在每个顶点上各有一份 `Path`。
- **`Path` 刻意保持极小**：只存 `arrival_`、`required_` 与前驱指针 `prev_path_`；一条完整路径靠指针回溯，不复制整串数据。
- **`ClkInfo` 与 `TagGroup`**：前者带时钟沿与传播信息（含 CRPR 的时钟路径），后者是 Tag 的聚合，由 `TagGroupBldr` 用 `tagMatchPath` / `setMatchPath` / `insertPath` 批量建。

把时钟模式与这两个方向放在一张图里：

<figure markdown>
  ![两种时钟模式与 arrival / required 两个方向](../../assets/figures/fig-sta-directions.svg)
  <figcaption markdown="1">上：Ideal 与 Propagated 两种时钟模式；下：arrival 前向、required 后向；底部 slack 恒为两者之差。</figcaption>
</figure>

- **Ideal（理想，默认）**：布局布线之前用，把时钟网络的延迟直接弃掉、skew 记 0，只用来做预算；
- **Propagated（传播）**：布局布线之后用，把时钟从源到发射与捕获触发器引脚的真实延迟都算进去，于是 $\text{clock skew}=t_{\text{capture}}-t_{\text{launch}}$ 从假设变成实测量；
- **arrival（前向传播）**：每级用前一级的 transition 查本征延迟，形成「转换时间 → 延迟 → 新转换时间」的级联，一路加到捕获端；
- **required（后向传播）**：从输出端口或数据引脚出发，按建立或保持约束逐段往回扣减，扣到同一个发射时钟沿；
- **slack**：$\text{slack}=\text{required}-\text{arrival}$，两者都相对发射时钟沿记录。

<figure markdown>
  ![静态时序分析的四个步骤](../../assets/figures/sta/sta-01-four-steps.webp)
  <figcaption markdown="1">STA 不跑仿真：读门级网表、时序库与 SDC，把所有路径按时序图遍历一遍，逐条检查建立与保持。</figcaption>
</figure>

- 输入与建模：网表给连接，`.lib` 给每条弧的延迟，SDC 给时钟与输入输出延迟。
- 时序图与路径：顶点是引脚、边是弧，按起点（输入端口或触发器）与终点分类，取最慢与最快两种情形。
- 建立与保持：$T_{\text{setup}}$ 要求数据在时钟沿前稳定，$T_{\text{hold}}$ 要求沿后继续保持，slack 为负即违例。
- 报告与收敛：先修最差的一条，改完重跑，直到 slack 全为正——它只回答时序收不收敛，不判断功能对不对。

## setup 与 hold：两条方向相反的生死线

setup 与 hold 是同一个触发器对数据的两个要求，方向相反：

<figure markdown>
  ![setup 与 hold 窗口](../../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">阴影区是数据必须保持稳定的窗口：时钟沿之前一段是 Tsetup，之后一段是 Thold。数据落在窗口内就是违例；底部红字分别说明「来太晚」与「变太快」两类失败。</figcaption>
</figure>

- **setup**：数据必须比时钟沿早 Tsetup 稳定。违例意味着数据来太晚，路径太长或周期太短。
- **hold**：时钟沿之后数据还得稳住 Thold。违例意味着数据变得太快——这条路径太短，且与时钟周期无关。

两者的 corner 依赖正好相反，这也是 STA 必须跑多 corner 的根本原因：

| 检查 | 最坏 corner | 为什么 |
| --- | --- | --- |
| setup | 慢角 `ss`（低压高温） | 单元与线都变慢，arrival 变大，required 不变 |
| hold | 快角 `ff`（高压低温） | 数据路径变快，越容易抢在时钟沿之后还继续变化 |

!!! warning "hold 违例不能靠降频修"
    setup 违例可以降频（周期变长，required 变大）。但 hold 的 required 里没有周期项，降频完全无效，只能往短路径里加延迟或调整时钟树。所以「先修 setup 再看 hold」的顺序是错的，很多流程会先保证 hold 干净。

## OCV、CPPR 与 AOCV/POCV

真实芯片上同一批单元也会有快有慢，这叫片上偏差（OCV，on-chip variation）。工具的处理方式是在最坏路径的延迟上乘一个 derate 系数（例如 1.05），给悲观留余量。

但这样做会重复悲观：如果 launch 与 capture 的时钟共享同一段树，那么这段公共路径不可能同时「最慢」和「最快」。CPPR（common path pessimism removal，公共路径悲观消除，Synopsys 叫 CRPR：把共享时钟段被重复算掉的悲观还回来）就是把这段公共路径上的晚-早差补回来：

$$\text{credit}=(\text{late}-\text{early})\big|_{\text{common path}}$$

AOCV（advanced OCV）与 POCV（parametric OCV）是两种更细的模型：前者按级数与物理距离给出随路径长度变化的 derate，后者把延迟当成随机变量做统计求和（均值 + 方差）。名字不同，目的都是「少一点保守」——保守过头会让设计为了不存在的违例反复返工。

推导细节、CRPR 的返还公式与三代的适用范围，见 [3.7 OCV：片上变异](../18-ocv.md)。

<figure markdown>
  ![时序签核：所有 corner 都要正 slack](../../assets/figures/sta/sta-04-corner-pairs.webp)
  <figcaption markdown="1">时序签核看的是所有 corner 下的最差组合，而不是典型情况。</figcaption>
</figure>

- setup 怕太慢（慢工艺、低电压、高温），hold 怕太快（快工艺、高电压、低温），两者要在同一套寄生下同时成立。
- slack 为负即违例，单位 ns 或 ps；$\text{setup slack}=(T+t_{\text{capture}}-t_{\text{launch}})-t_{\text{data}}-t_{\text{setup}}$。
- 三个易漏点：OCV/AOCV/POCV 的建模、CPPR 返还的 credit、CRPR 与 SI（signal integrity，信号完整性：串扰带来的额外延迟与噪声）串扰。

## 下一步

再看报告：DRV 这三条硬门槛、OpenSTA 的输出怎么读，以及修违例要动哪一层，见 [3.3.2 DRV、报告与修违例](02-reports.md)。

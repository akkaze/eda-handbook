---
title: "概念：物理实现"
description: "物理实现这一组词条：floorplan 与利用率、HPWL、合法化、track/via/层栈、拥塞、CTS 与 skew、PDN 与 IR drop、天线效应。"
---

# 概念：物理实现

这一组词都出现在「把网表放成几何」的过程中，顺序大致是 floorplan → 布局 → 合法化 → CTS → 布线；每个词条仍然按「是什么 → 公式 → 图 → 坑」四段写。

同一张版图在四个尺度上被讨论：分区、GCell（global routing cell，全局布线的网格单元）网格、层剖面，以及回到 DRV（design rule violation，设计规则违例）的反馈。

<figure markdown>
  ![芯片物理结构的四级尺度](../assets/figures/concepts/phys-01-four-scales.webp)
  <figcaption markdown="1">同一版图的四级尺度，DRV 是在真实几何上被检出的。</figcaption>
</figure>

- **芯片分区**：Tile 是并行调度的最小单元，一块 die 由若干 Tile 拼成。
- **GCell 网格**：节点是格点、边是可选布线方向，DRV（短路 / 间距违规）在这个粒度上被检出。
- **布线层剖面**：M3 / M5 纵向、M4 / M6 横向，Via 换层，最下面是标准单元与引脚层。
- **DRV 反馈**：布线 → 验证 → DRV marker → 下一轮迭代，marker 的数量决定下一轮策略。

## 物理实现

### floorplan 与利用率

**是什么**：把 die（芯片边界）与 core（可放单元的区域）定下来，摆好 IO pin 与大块 macro（SRAM、PLL），拉一版供电网络。利用率就是单元总面积除以 core 面积，即 $\mathrm{utilization} = \sum A_{cell} / A_{core}$。

**公式**：

$$
\mathrm{utilization} = \frac{\sum A_{cell}}{A_{core}}
$$

**坑**：利用率高不等于好。超过 85% 通常布不通，因为布线需要通道空间。

### HPWL（半周长线长）

**是什么**：估计一条 net 需要多长的最常用指标——把所有引脚框进一个包围盒，取半周长。它不需要真实布线，所以布局阶段用它做目标函数。

**公式**：

$$
\mathrm{HPWL}(e) = \big(\max_i x_i - \min_i x_i\big) + \big(\max_i y_i - \min_i y_i\big)
$$

<figure markdown>
  ![HPWL 包围盒](../assets/figures/fig-hpwl.svg)
  <figcaption markdown="1">五个单元被一个包围盒框住，宽 + 高就是这条 net 的 HPWL。</figcaption>
</figure>

**坑**：HPWL 对小 net 准、对大 net 偏乐观；它也不反映拥塞，所以布局还要加密度与拥塞惩罚项。

### 合法化（legalization）

**是什么**：解析布局算出的坐标是连续的，可能互相重叠、也可能不在 row 上。合法化把它们吸附到最近的合法位置（对齐 site、落进 row、消除重叠），并尽量少改动原位置。

**公式**（位移最小化）：

$$
\min \sum_i \big\| p_i - p_i^{legal} \big\|_1
\quad \text{s.t. 不重叠、对齐 site}
$$

**坑**：合法化之后 HPWL 会变差。如果布局阶段不考虑密度，合法化会"挤爆"局部区域。

### track / via / 层栈

**是什么**：布线资源是分层的网格。每层有固定间距（pitch），可走线的中心线叫 track；层与层之间用 via 连接；相邻层通常方向正交（水平/垂直交替）以降低串扰。

**公式**（一层能容纳的走线数）：

$$
N_{track} = \left\lfloor \frac{W_{core}}{\mathrm{pitch}} \right\rfloor
$$

**坑**：pin 密度比单元密度更容易导致布不通——一个单元周围的 pin 数量受 track 数限制。

### 拥塞（congestion）

**是什么**：需求（要过的 net 数）超过供给（可用 track 数）的地方。全局布线用 gcell 统计 overflow，详细布线才会真正撞墙。

**公式**：

$$
\mathrm{overflow} = \max\big(0,\; \mathrm{demand} - \mathrm{capacity}\big)
$$

<figure markdown>
  ![布线流程](../assets/figures/fig-routing.svg)
  <figcaption markdown="1">全局布线只决定"大致走哪"，详细布线才落到具体 track 与 via。</figcaption>
</figure>

**坑**：局部拥塞常常是布局造成的。正确做法是回退布局并加密度惩罚，而不是在布线器里死磕。

### CTS、skew 与 latency

**是什么**：时钟要送到每个触发器，且尽量同时到达。CTS（clock tree synthesis，时钟树综合）插入 buffer 构成时钟树；skew 是最早与最晚到达之差，latency 是从时钟源到叶子的总延迟。

**公式**：

$$
\mathrm{skew} = \max_i t_i - \min_i t_i, \qquad
\mathrm{latency} = \max_i t_i
$$

（有的工具把 latency 报成根到叶的平均延迟，看报告时先确认口径。）

<figure markdown>
  ![时钟树](../assets/figures/fig-clock-tree.svg)
  <figcaption markdown="1">三级 buffer 把时钟分到三个叶子；不同深度的路径天然产生 skew。</figcaption>
</figure>

**坑**：CTS 之后所有时序都要重算，因为时钟不再是理想网络。CTS 前看到的 slack 只能当参考。

### PDN 与 IR drop

**是什么**：供电网络（power delivery network）由金属网格与 stripe 组成。电流流过金属与 via 的电阻会产生压降，让单元实际拿到的电压低于标称值，延迟随之变慢。

**公式**：

$$
V_{cell} = V_{DD} - I \cdot R_{pdn}, \qquad
P_{dyn} = \alpha \, C \, V_{DD}^2 \, f
$$

**坑**：IR drop 是**局部**现象，平均值合格不代表每个单元都合格；热点常在宏单元附近与芯片中心。

### 天线效应（antenna）

**是什么**：等离子刻蚀时，长金属线会收集电荷；如果这条线只连到栅极，电荷没有泄放路径，就可能击穿栅氧。判定看「金属面积 / 栅面积」的比值。

**公式**：

$$
\mathrm{antenna\ ratio} = \frac{A_{metal}}{A_{gate}} \le \mathrm{limit}
$$

**坑**：修法有两条——把长线跳到更高层（断开累积），或插反向二极管泄放。跳层会引入更多 via，可能带来新的 DRC。

## 同一件事，五种回答

这一页的词最后都落回同一个问题：逻辑对象如何落到物理资源上，算法又如何读到物理约束。五个开源项目给出的答案不同，差别只在两点——物理约束在**哪里**被编码、又在**何时**被读取。

<figure markdown>
  ![五种物理映射范式](../assets/figures/concepts/phys-02-five-paradigms.webp)
  <figcaption markdown="1">同一个问题、五种回答，区别在于物理约束在何处编码、又在何时被读取。</figcaption>
</figure>

- **nextpnr**：规则下放给架构代码。物理结构是 POD（plain old data，扁平纯数据）表（`Bel` / `Pip` / `Wire` 索引），逻辑→物理是 BEL 端口 → `wires[]` → tile wire，搜索时逐 pip 调 `checkPipAvail`。
- **TritonRoute**：规则编码为网格代价。物理结构是 3D 网格加 GCell 边界 pin，边代价是 $\text{base} + \text{DRC} + \text{Shape} + \text{Marker}$。
- **OpenDB**：物理存在建模成可查询的库。分页表对象加 `dbBox` / `dbSBox` 几何基元，逻辑→物理是 `dbMTerm` / `dbMPin` → `dbITerm`（实例）。
- **OpenSTA**（开源静态时序分析器）：刻意剥离物理细节。Vertex / Edge 不含几何，靠 `vertexIndex` 把引脚映射成顶点，延迟只查 Liberty 与 SPEF（standard parasitic exchange format，寄生 RC 文件）。
- **TritonCTS**：物化推迟到构建之后。逻辑时钟树一次性写入 `dbInst` / `dbNet`，构建期只做合法性检查，物化后再做延迟平衡。

## 下一步

最后一组是签核与速查：DRC、LVS、RCX 与 SPEF、功耗的两半，以及文件格式与单位表，见 [6.1.3 验证、格式与单位](03-verify.md)。

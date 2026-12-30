---
title: 概念、公式与图解
description: EDA 核心概念手册——网表、标准单元、AIG、Liberty、slack、CPPR、HPWL、DRC、LVS 等，每个概念一段白话定义、一张图、一个公式。
---

# 概念、公式与图解

这是全书的查阅页：把散落在各章里的名词集中在一处，每个词条按「**是什么 → 公式 → 图（可选）→ 坑在哪**」四段写。它不替代章节正文，而是在你读报告、看 log、和人讨论时用来对齐定义。

词条按设计阶段分组：网表与时序在前，物理实现居中，验证与签核在后。全部例子仍共用那个四行 RTL：`y = (a & b) | (~c & d)`，`q <= y`。

## 一、设计与网表

### RTL（寄存器传输级）

**是什么**：一种描述方式——把电路看成「寄存器 + 寄存器之间的组合逻辑」，只在时钟沿更新寄存器。RTL 描述的是**行为**，不是结构，所以同一段 RTL 可以综合成面积优先或速度优先两种网表。

**公式**（同步电路的更新语义）：

$$
q_{n+1} = f\big(q_n,\; x_n\big), \qquad \text{仅在 } \mathrm{clk} \uparrow \text{ 时生效}
$$

**坑**：RTL 里能写的不等于能综合的。`#10` 延时、`initial`、`$display`、`while` 循环都属于仿真语义。

### 网表（Netlist）

**是什么**：电路的「接线清单」——有哪些单元实例（instance）、每个实例的哪个引脚（pin）连到哪条线（net）。RTL 是人写的意图，网表是工具产出的具体电路。

**公式**（三个计数，综合/提取/LVS 都在数它们）：

$$
\text{cells} = |\{\text{instance}\}|, \quad
\text{nets} = |\{\text{net}\}|, \quad
\text{pins} = \sum_{c} |\text{pins}(c)|
$$

<figure markdown>
  ![RTL 到网表](assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">四行 RTL 综合后变成 5 个标准单元；这个网表会一直「活」到 GDS。</figcaption>
</figure>

**坑**：网表里的连线是**理想线**——没有长度、没有电阻，所以网表阶段的时序结果永远偏乐观。

### 标准单元（Standard Cell）

**是什么**：工艺库里预先设计好的逻辑门或触发器，高度统一（row height），宽度按 site 网格取整数倍，电源/地轨对齐，像乐高块一样可以整行摆放。名字里的数字是驱动强度：`nand2_1` 是最小驱动，`nand2_4` 是四倍驱动。

**公式**（布局面积与利用率的关系）：

$$
A_{core} \;\ge\; \frac{\sum_i A_{cell,i}}{\mathrm{utilization}}
$$

**坑**：同一个逻辑门的不同驱动强度，面积可能差 4 倍、延迟差一半。综合与时序修复大量时间都花在换驱动强度上。

### AIG 与工艺映射

**是什么**：AIG（And-Inverter Graph）是综合内部的中间表示，只有两类节点：二输入 AND 和取反边。任何逻辑都能写进去——OR 就是「两个取反输入做 AND 再取反」。工艺映射则是把 AIG 的子图**匹配**成库里真实存在的单元。

**公式**：

$$
\mathrm{OR}(x,y) = \lnot(\lnot x \cdot \lnot y)
$$

<figure markdown>
  ![AIG 到 NAND](assets/figures/fig-aig-mapping.svg)
  <figcaption markdown="1">库里没有 OR 门，但 NAND-NAND 结构天然实现 OR，映射器就利用这一点。</figcaption>
</figure>

**坑**：映射目标通常是「面积最小」或「延迟最小」二选一，二者不可同时最优；脚本参数一改，网表结构就完全不同。

### 逻辑等价检查（LEC）

**是什么**：用数学证明两个电路功能相同，而不是靠跑激励碰运气。做法是构造 miter：把两个电路的同名输入接在一起，对应输出接 XOR，然后问 SAT 求解器「有没有一组输入让某个 XOR 为 1」。

**公式**：

$$
\mathrm{UNSAT}\Big(\text{miter}(C_{rtl},\, C_{net})\Big)
\;\Longleftrightarrow\;
C_{rtl} \equiv C_{net}
$$

**坑**：等价性依赖**初始状态假设**。复位序列没建模时，LEC 可能报「不等价」，而这其实是假设不一致，不是设计错。

## 二、时序

### 时钟、触发器与 setup/hold

**是什么**：触发器在时钟有效沿采样输入。围绕这个沿有两条生死线：数据必须在沿**之前**稳定一段时间（setup），并在沿**之后**再稳定一段时间（hold）。

<figure markdown>
  ![setup 与 hold](assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">红色窗口是 setup，蓝色窗口是 hold；数据变化点落进窗口就是违例。</figcaption>
</figure>

**公式**（单周期路径的约束）：

$$
T_{clk} \;\ge\; T_{clk2q} + T_{logic} + T_{setup} - T_{skew}
$$

**坑**：setup 违例看慢工艺角（SS），降频能修；hold 违例看快工艺角（FF），降频**修不了**，只能加延迟或改布线。

### arrival / required / slack

**是什么**：信号实际到达时间（arrival）、允许的最晚到达时间（required）、两者之差（slack）。slack ≥ 0 表示这条路径合格。

**公式**：

$$
\mathrm{slack} = \mathrm{required} - \mathrm{arrival}
$$

<figure markdown>
  ![时序路径](assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">一条 reg-to-reg 路径的四个时间量：Tclk2q、Tlogic、Tskew、Tsetup。</figcaption>
</figure>

**坑**：报告里的 WNS 是**所有路径中最差的 slack**（Worst Negative Slack），TNS 是所有负 slack 之和。WNS 为 0 而 TNS 很负，说明违例路径多但都不严重。

### corner（PVT）

**是什么**：工艺（Process）、电压（Voltage）、温度（Temperature）的组合。SS/0.99V/125°C 是慢角，FF/1.1V/-40°C 是快角。同一份网表在不同 corner 下的延迟可以差 2-3 倍。

**公式**（一阶直觉）：

$$
t_{pd} \propto \frac{C_L \, V_{DD}}{(V_{DD} - V_{th})^{\alpha}}
$$

**坑**：只跑一个 corner 的时序报告没有意义。签核至少要看 setup 最慢角与 hold 最快角。

### OCV 与 CPPR

**是什么**：OCV（on-chip variation）承认同一芯片上不同位置的延迟会有偏差，于是给数据路径加「晚」、给时钟路径加「早」，人为制造悲观。CPPR（common path pessimism removal）把公共时钟路径上重复计算的悲观消掉——同一段时钟线不可能既慢又快。

**公式**（加入 OCV 与 CPPR 后的 required）：

$$
\mathrm{required} = T_{period} + T_{skew}^{late} - T_{setup} + \mathrm{CPPR}
$$

**坑**：CPPR 是"补回"而不是"放宽"，它只对**真实存在**的公共路径生效；时钟树结构一改，credit 就变。

### Liberty 时序库

**是什么**：单元延迟与功耗的数据库。核心是查找表：以输入转换时间（input transition）和输出负载（output load）为两个轴，查 cell delay。NLDM 用电压源模型，CCS/ECSM 用电流源模型，精度更高、文件更大。

**公式**（查表 + 插值）：

$$
t_{cell} = \mathrm{LUT}\big(t_{in},\, C_{load}\big)
$$

**坑**：库里有多个 corner 的 .lib，读错一个，整份时序报告就作废。`report_checks` 前先确认 `read_liberty` 的是哪个角。

## 三、物理实现

### floorplan 与利用率

**是什么**：把 die（芯片边界）与 core（可放单元的区域）定下来，摆好 IO pin 与大块 macro（SRAM、PLL），拉一版供电网络。利用率 = 单元总面积 / core 面积。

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
  ![HPWL 包围盒](assets/figures/fig-hpwl.svg)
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
  ![布线流程](assets/figures/fig-routing.svg)
  <figcaption markdown="1">全局布线只决定"大致走哪"，详细布线才落到具体 track 与 via。</figcaption>
</figure>

**坑**：局部拥塞常常是布局造成的。正确做法是回退布局并加密度惩罚，而不是在布线器里死磕。

### CTS、skew 与 latency

**是什么**：时钟要送到每个触发器，且尽量同时到达。CTS 插入 buffer 构成时钟树；skew 是最早与最晚到达之差，latency 是从时钟源到叶子的总延迟。

**公式**：

$$
\mathrm{skew} = \max_i t_i - \min_i t_i, \qquad
\mathrm{latency} = \max_i t_i
$$

（有的工具把 latency 报成根到叶的平均延迟，看报告时先确认口径。）

<figure markdown>
  ![时钟树](assets/figures/fig-clock-tree.svg)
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

## 四、验证与签核

### DRC（设计规则检查）

**是什么**：用工艺厂给的一套几何规则检查版图：最小宽度、最小间距、包围、密度、via 规则等。DRC 干净是流片的硬门槛。

**公式**（间距规则的形式）：

$$
\mathrm{space}(A,B) \ge \max\big(s_{min},\; f(\text{width},\text{layer})\big)
$$

<figure markdown>
  ![签核检查](assets/figures/fig-signoff.svg)
  <figcaption markdown="1">签核是六项独立检查的集合；任何一项不过都要回到布局布线。</figcaption>
</figure>

**坑**：DRC 规则有上千条，且随工艺节点爆炸式增长；「我本地 KLayout 跑过」不等于「工厂认定通过」，因为规则文件版本可能不同。

### LVS（版图与原理图一致性）

**是什么**：从版图提取出晶体管与连接关系，与源网表比对，要求两者**同构**：节点一一对应、器件类型一致、连接关系保持。不等价意味着版图少连、多连或接错。

**公式**（图同构的形式化）：

$$
\exists\, \phi: V_{lay} \to V_{sch} \ \text{双射}, \quad
(u,v) \in E_{lay} \iff (\phi(u),\phi(v)) \in E_{sch}
$$

**坑**：LVS 通过不代表功能正确——它只证明"版图和你给的网表一致"，网表本身错它也放行。

### RCX 与 SPEF

**是什么**：寄生提取（RC extraction）从版图几何算出每段线的电阻与电容，写成 SPEF 反标回 STA。这是 signoff 时序与 PnR 内时序结果不同的主要原因。

**公式**（分布式 RC 线的 Elmore 延迟）：

$$
t_{Elmore} = \sum_i R_i \sum_{j \ge i} C_j
$$

**坑**：提取精度取决于层信息与工艺文件；用错 tech LEF 或 corner，SPEF 就是错的，后面所有时序结论都不可信。

### 功耗的两个部分

**是什么**：动态功耗来自充放电与短路电流，静态功耗来自漏电。前者随频率线性增长，后者随工艺缩小占比越来越大。

**公式**：

$$
P_{total} = \underbrace{\alpha C V_{DD}^2 f}_{\text{dynamic}} + \underbrace{I_{leak} V_{DD}}_{\text{static}}
$$

**坑**：降频只降动态功耗；漏电要靠电源门控（power gating）与多阈值单元（HVT/LVT 混用）。

## 五、文件格式速查

| 后缀 | 是什么 | 谁写 | 谁读 |
| --- | --- | --- | --- |
| `.v` / `.sv` | RTL 或门级网表 | 人 / 综合器 | 仿真器、综合器、PnR |
| `.sdc` | 时序约束（时钟、IO 延时） | 人 / 脚本 | 综合器、STA、PnR |
| `.lib` | Liberty 时序功耗库 | 工艺厂 | 综合器、STA、PnR |
| `.lef` | 单元物理抽象与层规则 | 工艺厂 | PnR |
| `.def` | 布局布线后的物理数据库 | PnR | PnR、STA、版图工具 |
| `.spef` | 寄生 RC | 提取工具 | STA |
| `.gds` / `.oas` | 版图几何 | PnR / 版图编辑 | DRC、LVS、工厂 |
| `.json` | Yosys 网表（FPGA 流程） | Yosys | nextpnr |
| `.pcf` / `.lpf` | FPGA 引脚约束 | 人 | nextpnr |

<figure markdown>
  ![格式与工具](assets/figures/fig-formats.svg)
  <figcaption markdown="1">格式就是阶段之间的接口：上一阶段的输出文件，就是下一阶段的输入。</figcaption>
</figure>

## 六、单位与缩写

| 缩写 | 全称 | 一句话 |
| --- | --- | --- |
| WNS | Worst Negative Slack | 最差路径的负 slack，最常用的收敛指标 |
| TNS | Total Negative Slack | 所有负 slack 之和，反映违例面 |
| DRV | Design Rule Violation | 时序侧的转换/电容/扇出违例 |
| CTS | Clock Tree Synthesis | 时钟树综合 |
| PnR | Place and Route | 布局布线 |
| PDK | Process Design Kit | 工艺设计套件 |
| LUT | Look-Up Table | FPGA 里实现组合逻辑的查找表 |
| ECO | Engineering Change Order | 不改整体流程的局部修补 |
| NRE | Non-Recurring Engineering | 一次性工程费用 |

想按阶段顺序读，回到[1.2 全流程总览](intro/02-flow-overview.md)；想立刻动手，去[5.1 环境搭建](labs/15-setup.md)。

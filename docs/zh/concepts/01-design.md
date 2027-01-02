---
title: "概念：设计与时序"
description: "设计与时序两组的词条：RTL、网表、标准单元、AIG 与工艺映射、LEC，以及时钟与 setup/hold、arrival/required/slack、corner、OCV 与 CPPR、Liberty。"
---

# 概念：设计与时序

这是全书的查阅页：把散落在各章里的名词集中在一处，每个词条按「**是什么 → 公式 → 图（可选）→ 坑在哪**」四段写。它不替代章节正文，而是在你读报告、看 log、和人讨论时用来对齐定义。

词条按设计阶段分组：网表与时序在前，物理实现居中，验证与签核在后。全部例子仍共用那个四行 RTL：`y = (a & b) | (~c & d)`，`q <= y`。

## 设计与网表

### RTL（寄存器传输级）

**是什么**：RTL（register transfer level）是一种描述方式——把电路看成「寄存器 + 寄存器之间的组合逻辑」，只在时钟沿更新寄存器。RTL 描述的是**行为**，不是结构，所以同一段 RTL 可以综合成面积优先或速度优先两种网表。

**公式**（同步电路的更新语义）：

$$
q_{n+1} = f\big(q_n,\; x_n\big), \qquad \text{仅在 } \mathrm{clk} \uparrow \text{ 时生效}
$$

**坑**：RTL 里能写的不等于能综合的。`#10` 延时、`initial`、`$display`、`while` 循环都属于仿真语义。

### 网表（Netlist）

**是什么**：电路的「接线清单」——有哪些单元实例（instance）、每个实例的哪个引脚（pin）连到哪条线（net）。RTL 是人写的意图，网表是工具产出的具体电路。

**公式**（三个计数，综合/提取/LVS（layout versus schematic，版图与网表一致性检查）都在数它们）：

$$
\text{cells} = |\{\text{instance}\}|, \quad
\text{nets} = |\{\text{net}\}|, \quad
\text{pins} = \sum_{c} |\text{pins}(c)|
$$

<figure markdown>
  ![RTL 到网表](../assets/figures/fig-rtl-to-netlist.svg)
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
  ![AIG 到 NAND](../assets/figures/fig-aig-mapping.svg)
  <figcaption markdown="1">库里没有 OR 门，但 NAND-NAND 结构天然实现 OR，映射器就利用这一点。</figcaption>
</figure>

**坑**：映射目标通常是「面积最小」或「延迟最小」二选一，二者不可同时最优；脚本参数一改，网表结构就完全不同。

### 逻辑等价检查（LEC）

**是什么**：用数学证明两个电路功能相同，而不是靠跑激励碰运气。做法是构造 miter：把两个电路的同名输入接在一起，对应输出接 XOR，然后问 SAT（satisfiability，布尔可满足性）求解器「有没有一组输入让某个 XOR 为 1」。

**公式**：

$$
\mathrm{UNSAT}\Big(\text{miter}(C_{rtl},\, C_{net})\Big)
\;\Longleftrightarrow\;
C_{rtl} \equiv C_{net}
$$

**坑**：等价性依赖**初始状态假设**。复位序列没建模时，LEC 可能报「不等价」，而这其实是假设不一致，不是设计错。

## 时序

### 时钟、触发器与 setup/hold

**是什么**：触发器在时钟有效沿采样输入。围绕这个沿有两条生死线：数据必须在沿**之前**稳定一段时间（setup），并在沿**之后**再稳定一段时间（hold）。

<figure markdown>
  ![setup 与 hold](../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">红色窗口是 setup，蓝色窗口是 hold；数据变化点落进窗口就是违例。</figcaption>
</figure>

**公式**（单周期路径的约束）：

$$
T_{clk} \;\ge\; T_{clk2q} + T_{logic} + T_{setup} - T_{skew}
$$

**坑**：setup 违例看慢工艺角（SS），降频能修；hold 违例看快工艺角（FF），降频**修不了**，只能加延迟或改布线。

### arrival / required / slack

**是什么**：信号实际到达时间（arrival）、允许的最晚到达时间（required）、两者之差（slack）。$\text{slack} \ge 0$ 表示这条路径合格。

**公式**：

$$
\mathrm{slack} = \mathrm{required} - \mathrm{arrival}
$$

<figure markdown>
  ![时序路径](../assets/figures/fig-sta-path.svg)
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

## 下一步

下一组词都在「把网表放成几何」的过程里：floorplan、HPWL、合法化、track 与拥塞，见 [6.1.2 物理实现](02-physical.md)。

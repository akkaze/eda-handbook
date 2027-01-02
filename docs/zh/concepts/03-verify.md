---
title: "概念：验证、格式与单位"
description: "验证与签核的词条（DRC、LVS、RCX 与 SPEF、功耗的两个部分），加一份文件格式速查与单位缩写表。"
---

# 概念：验证、格式与单位

这一组回答「这份版图和电路到底对不对、能不能造」，末尾附文件格式与缩写速查，读报告时对着查。

## 验证与签核

### DRC（设计规则检查）

**是什么**：DRC（design rule check）用工艺厂给的一套几何规则检查版图：最小宽度、最小间距、包围、密度、via 规则等。DRC 干净是流片（tapeout，把版图交付工厂生产）的硬门槛。

**公式**（间距规则的形式）：

$$
\mathrm{space}(A,B) \ge \max\big(s_{min},\; f(\text{width},\text{layer})\big)
$$

<figure markdown>
  ![签核检查](../assets/figures/fig-signoff.svg)
  <figcaption markdown="1">签核是六项独立检查的集合；任何一项不过都要回到布局布线。</figcaption>
</figure>

**坑**：DRC 规则有上千条，且随工艺节点爆炸式增长；「我本地 KLayout 跑过」不等于「工厂认定通过」，因为规则文件版本可能不同。

### LVS（版图与原理图一致性）

**是什么**：LVS（layout versus schematic）从版图提取出晶体管与连接关系，与源网表比对，要求两者**同构**：节点一一对应、器件类型一致、连接关系保持。不等价意味着版图少连、多连或接错。

**公式**（图同构的形式化）：

$$
\exists\, \phi: V_{lay} \to V_{sch} \ \text{双射}, \quad
(u,v) \in E_{lay} \iff (\phi(u),\phi(v)) \in E_{sch}
$$

**坑**：LVS 通过不代表功能正确——它只证明"版图和你给的网表一致"，网表本身错它也放行。

### RCX 与 SPEF

**是什么**：RCX（RC extraction，寄生提取）从版图几何算出每段线的电阻与电容，写成 SPEF（standard parasitic exchange format，寄生 RC 文件）反标回 STA（static timing analysis，静态时序分析）。这是 signoff 时序与 PnR（place and route，布局布线）内时序结果不同的主要原因。

**公式**（分布式 RC 线的 Elmore 延迟）：

$$
t_{Elmore} = \sum_i R_i \sum_{j \ge i} C_j
$$

**坑**：提取精度取决于层信息与工艺文件；用错 tech LEF（library exchange format，层与 via 的工艺抽象）或 corner，SPEF 就是错的，后面所有时序结论都不可信。

### 功耗的两个部分

**是什么**：动态功耗来自充放电与短路电流，静态功耗来自漏电。前者随频率线性增长，后者随工艺缩小占比越来越大。

**公式**：

$$
P_{total} = \underbrace{\alpha C V_{DD}^2 f}_{\text{dynamic}} + \underbrace{I_{leak} V_{DD}}_{\text{static}}
$$

**坑**：降频只降动态功耗；漏电要靠电源门控（power gating）与多阈值单元（HVT/LVT 混用）。

## 文件格式速查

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
  ![格式与工具](../assets/figures/fig-formats.svg)
  <figcaption markdown="1">格式就是阶段之间的接口：上一阶段的输出文件，就是下一阶段的输入。</figcaption>
</figure>

## 单位与缩写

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

## 下一步

概念手册到这里结束。想把这些检查亲手跑一遍，去 [5.2 实验一：4 行 RTL 跑到 GDS](../labs/16-lab-rtl2gds.md)；想知道它们在真实项目里怎么排序、什么时候算电学全绿，回看 [3.5 签核与交付](../backend/signoff/01-two-stages.md)。工具与图的出处见 [致谢与许可](../acknowledgements.md)。


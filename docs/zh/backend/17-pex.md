---
title: 寄生提取（PEX）
description: 寄生提取把版图几何翻译成电阻与电容：为什么它必须排在详细布线之后，精度如何随流程推进分几次出现，以及它在签核链条里的位置与边界。
---

# 寄生提取（PEX）

综合 → 布局 → CTS → 布线 → **寄生提取** → 签核 STA / 功耗 / SI / EM-IR。

寄生提取（parasitic extraction，PEX，也写作 RCX）做的就是这一格：把版图几何翻译成电路。输入是几何（DEF（design exchange format，布局布线后的几何数据库）或 GDSII 加工艺文件），输出是电学模型（SPEF / DSPF，后者是带详细节点层次的寄生格式，必要时再转成 SDF（standard delay format，把延时反标进门级仿真的格式）给门级仿真）。它不移动任何图形，也不优化任何路径——**只翻译几何，不做优化**。

RC 同时决定四件事，建模精度则决定你多早能看到问题、要多晚才敢相信结果。

<figure markdown>
  ![互连 RC 影响什么、建模精度影响什么](../assets/figures/pex/pex-03-rc-impacts.webp)
  <figcaption markdown="1">RC 决定时序、功耗、信号完整性与可靠性；精度分层决定代价与可信度。</figcaption>
</figure>

- **时序**：延迟正比于 $R \times C$，长线的 RC 随长度平方增长；建立与保持检查同时受影响。
- **功耗**：动态功耗正比于 $C \times V^2 \times f$；电源线上的 $R$ 造成 IR drop（电压降），反过来又拉长单元延迟。
- **信号完整性**：线间耦合电容 $C_c$ 引发串扰噪声，叠加在被干扰的那根线（victim）上。
- **可靠性与面积**：窄线受电迁移（EM，electromigration）限制载流；为降 RC 而加宽、加缓冲，又吃掉布线面积。
- 精度是分层的：快速估算（单位长度 $R_p$、$C_p$ 乘线长）→ 集总 π/T 模型 → 分布式 RC 树 → 全波 SPICE，越准越慢。

## 在流程里的位置

<figure markdown>
  ![综合 → 布局 → CTS → 布线 → PEX → 签核 → 功耗 → SI → EM-IR，以及几何变化后的回环](../assets/figures/fig-pex-flow.svg)
  <figcaption markdown="1">提取之后，四项电学检查共用一份 SPEF。</figcaption>
</figure>

- 从布线出来先进 PEX（parasitic extraction，寄生提取），产出的 SPEF 同时供给签核 STA、功耗、SI（signal integrity，信号完整性）与 EM-IR（电迁移与电压降）。
- 任一项飘红就打回 ECO（engineering change order，工程变更单）：修 DRC、加 fill、挪 macro。
- 只要几何变了，上一轮的提取结果立即作废，必须从重跑提取重新开始。

- PEX 在环上是唯一同时「依赖几何、又被下游全部依赖」的节点。

它排在布线之后不是流程习惯，而是物理必然：在布线之前，线的层、宽、间距、邻线关系都还没定，没有东西可翻译。反过来，任何让几何发生变化的事件之后，上一轮算出来的 SPEF 就过期了，必须重跑——这也是签核流程里 ECO 常常一跑一整晚的原因。

## 输入与输出

| 侧 | 具体内容 |
| --- | --- |
| 输入 | 几何：DEF（布线后、GDS 导出前）或 GDSII（含 fill，最完整）；工艺：层定义、介电常数、方块电阻、单位面积/边缘电容的查找表；单元库：单元内部的 RC 或引脚电容 |
| 输出 | SPEF 或 DSPF：每根网被拆成若干 RC 段（R 节点 + 对地/耦合电容）；需要门级仿真时再转成 SDF |

同一份几何通常要按 RC corner 出多份 SPEF（Cworst、Cbest、RCworst、RCbest、Typical），各 corner 在签核里怎么用见 [3.5 签核与交付](signoff/01-two-stages.md)。SPEF 文件头会写清单位（pF、ohm、ns）与设计名，单位读错是最常见的一种「看起来全错」——所有延迟一起大了一千倍，先查单位，再查模型。

## 按精度分层：PEX 会出现好几次

同一个动作在流程里反复出现，只是精度不同。签核只认最后那一次。

同一个 RC 网络，在七个阶段用七种算法：精度逐级收紧，运行时间逐级变长。

<figure markdown>
  ![RC 在什么阶段影响、用什么算法](../assets/figures/pex/pex-04-rc-stages.webp)
  <figcaption markdown="1">七个阶段、七种算法，从按扇出估 RC 到 SPICE 矩阵求解。</figcaption>
</figure>

- 越靠左越便宜：综合期用线负载模型（WLM，wire load model，按扇出查线长与电容的统计表），布局期用单位长度 $R_p$、$C_p$ 乘线长。
- 越靠右越贵：布线后分段提取、时序优化用 Elmore 解树、签核 STA 读 SPEF 反标、签核 SI 与 IR 走 SPICE 与矩阵求解。
- 折中原则：关键路径与时钟网保留精细 RC，普通 net 压成 π 型或 T 型化简。

| 阶段 | 用的模型 | 用来做什么 |
| --- | --- | --- |
| 布局前 | wireload 模型或统计估算（按扇出折算线长与电容） | 早期可行性、时序预算 |
| 布局后、布线前 | 虚拟布线（virtual route）估算 | 快速 STA，判断方向对不对 |
| CTS 后 | 时钟网专项提取 | 算 skew（同一个时钟到达不同寄存器的时差）与整棵树延时 |
| 详细布线后 | 全三维场求解（或分层查表 + 场求解校正） | 签核 STA、功耗、串扰、EM-IR |
| metal fill 后 | 重新提取 | 填充图形改变电容，必须重算 |
| 封装 / 板级 | 封装 RLC 模型 | 系统级 SI |

越往后越准，也越慢：布局前那次是毫秒级的公式，详细布线后那次可能要跑几小时。工具链的设计原则是「前面用便宜的模型做决策，后面用贵的模型做判决」。

## 为什么必须在布线之后

金属线的电阻由几何直接决定：

$$R = \rho \frac{L}{W}$$

一根线的总电容分三部分：对地的平板电容、边缘电容，以及与邻线之间的耦合电容。

$$C_{\text{total}} = C_{\text{area}} + C_{\text{fringe}} + \sum C_{\text{coupling}}$$

整条路径的延迟则用 Elmore 近似累加——每一段电阻看到的是它下游所有电容之和：

$$t_d \approx \sum_i R_i \cdot \sum_{j\ge i} C_j$$

这三条式子里，层、宽度 $W$、长度 $L$、与邻线的间距、以及邻线平行的长度，全部由布线决定。换个层，$\rho$ 和单位电容都变；加宽，$R$ 降但 $C_{\text{area}}$ 升；靠近邻线，$C_{\text{coupling}}$ 升。所以布线器在内部报的延迟只是它自己的估算，真实值必须从真实几何提取出来。

<figure markdown>
  ![金属层堆叠（左）与同层两根线的截面（右）：W、T、S、H 四个尺寸](../assets/figures/fig-metal-stack.svg)
  <figcaption markdown="1">左</figcaption>
</figure>

- 金属层堆叠——M1 往上越厚，层间是 ILD（inter-layer dielectric，层间介质），最底下是 Si 衬底，换层就是用不同的 $\rho$ 与单位电容；右：同一层的两根线，电阻只由线宽 $W$ 与厚度 $T$ 决定，对地电容由到上下层的距离 $H$ 决定，耦合电容由线间距 $S$ 决定。

- 提取要做的事，就是把版图上量到的这几个数代进上面的式子。

### Elmore 怎么算

「每段电阻看到下游所有电容之和」是定义，要在 $O(n)$ 内算完全部节点，得在树上走两遍。

<figure markdown>
  ![Elmore 算法的原理与流程](../assets/figures/pex/pex-05-elmore.webp)
  <figcaption markdown="1">两遍树遍历：后序算下游电容，前序累加延迟。</figcaption>
</figure>

- 前置条件：无电阻环、电容全部接地、源到任一节点路径唯一——有环时「下游」就定义不清了。
- Pass 1（后序，叶 → 根）：$C_{ik} = C_k + \sum_{c \in \text{children}(k)} C_{ic}$，得到每个电阻的下游电容。
- Pass 2（前序，根 → 叶）：$T_k = T_{\text{parent}(k)} + R_k \cdot C_{1k}$，一遍得到所有节点延迟。
- 物理意义：$T_i$ 是冲激响应的一阶矩 $\int_0^\infty t\,h_i(t)\,dt$，也就是波形的「重心」；纯 RC 的 50% 延迟是 $0.693RC$，Elmore 给的是上界、偏保守。
- 长线结论：$T = \frac{1}{2}rCL^2$ 随长度平方增长，所以长线必须插中继缓冲器（repeater）。

!!! note "耦合电容为什么要单列"
    $C_{\text{coupling}}$ 不是对地的，它连接两根线：邻线翻转时，这根线上的电荷被推来推去，延迟会变长或变短。这就是串扰（SI）的来源，也是为什么 SI 必须用「带耦合电容的 SPEF」，而不是只有对地电容的简化模型。

### 从几何到 RC 电路的四步

提取不是「一次算完」，而是四步：切段、每段赋 R 与 C、拼成 RC 树、按需化简。

<figure markdown>
  ![互连寄生提取：版图几何如何变成 RC 电路](../assets/figures/pex/pex-06-layout-to-rc.webp)
  <figcaption markdown="1">切段 → 赋 R、C → 拼分布式 RC 树 → 需要时压成 π 型。</figcaption>
</figure>

- **切段**：在 pin、通孔、拐角、与邻线关系变化处切开——这些位置电场不连续，一段内部才近似均匀。
- **每段赋 R 与 C**：$R = R_\square \cdot \frac{L}{W}$（方块电阻乘长宽比），$C_g = C_{\text{area}} \cdot W L + C_{\text{fringe}} \cdot L$，耦合电容 $C_c = c_{\text{couple}} \cdot L_{\text{overlap}}$。
- **拼树**：每段的小 R 串联、小 C 挂地，得到最贴近物理的分布式 RC 梯形网络。
- **化简**：普通 net 压成 π 型（两端各 $C/2$、中间 $R$），关键 net 保留分布式模型；Elmore 再沿树累加 $R_j \cdot C_{\text{down},j}$ 求延迟。

## 和 DRC / LVS 的分工

DRC、LVS、PEX 读的是同一份几何——同一个 GDSII、同一套层定义、同一份工艺数据——但问的问题是三个：

- **DRC**（design rule check）问：这些形状造不造得出来。
- **LVS**（layout versus schematic）问：这些形状连出来的电路，是不是我要的那个。
- **PEX** 问：这个电路在电学上等于多少 R 和 C。

前两个的答案是离散的：过，或者一张违例清单。第三个的答案是连续的：一串电阻和电容。这个差别决定了顺序：**DRC / LVS 没干净就提取，等于给一个造不出来、或者接错了的电路算 RC**——数字再准也没有意义。

<figure markdown>
  ![版图几何先过 DRC、再过 LVS 两道门，才进 PEX；三者各自向下吐出违例清单、差异报告与 SPEF，违例回到改版图重跑，SPEF 进签核](../assets/figures/fig-geometry-checks.svg)
  <figcaption markdown="1">同一份几何依次过三道检查：DRC 与 LVS 的输出是离散的违例——形状不合法、连接对不上，都要回到版图修改、改完重跑；PEX 的输出是连续的 SPEF，直接进签核。</figcaption>
</figure>

- 前两道是门，不是可以跳过的并行分支：只有它们干净，后面那份 SPEF 才有讨论的价值。

### DRC 查的是几何合法性

规则不是一条，而是一组，按 PDK（process design kit，工艺厂给的设计套件）分档。最常见的四类，判据各不相同：

$$W \ge W_{\min}, \qquad S \ge S_{\min}, \qquad A \ge A_{\min}$$

$$D_{\min} \le \frac{A_{\text{metal}}(\text{window})}{A_{\text{window}}} \le D_{\max}$$

$$AR = \frac{A_{\text{metal}}}{A_{\text{gate}}} \le AR_{\max}$$

第一条是尺寸规则：单层图形的最小宽度、同层与邻层的最小间距、最小面积、上下层的覆盖（enclosure / overlap）。$W_{\min}$ 与 $S_{\min}$ 随层变化——上层厚、可以宽，下层细、必须窄，所以同一份版图在不同层上的违例数完全不成比例。

第二条是密度规则：化学机械抛光（CMP）要求每一块窗口内的金属、有源区占比落在区间里。太低，抛光时介质下陷；太高，金属被过度磨掉。这就是为什么布线后要插 fill——fill 不是为了电路，是为了让这一条通过。

第三条是天线规则：等离子刻蚀时，长金属像一根天线把电荷收集起来，压到栅氧化层上。比值是金属面积对栅面积，按层给上限；超了就在布线时跳层、或者加一个反偏二极管把电荷泄掉。

第四条是闩锁规则（图里没有单列）：阱接触、衬底接触与有源区之间的距离，以及保护环是否闭合。它和电路功能无关，只和芯片会不会被一次瞬态电流锁死有关。

所有阈值都来自工艺，不写在 RTL 里，也不写在综合脚本里。所以「DRC 通过」这句话不完整——换一个 PDK，同一份设计的违例会整批换掉。

### LVS 查的是连接一致性

LVS 做两件事：先从 GDS 里**抽**出器件和它们的连接关系（这一步和 PEX 共享几何解析，但只保留拓扑），形成一份「版图网表」；再把它和原始网表（CDL（circuit description language，网表的文本格式）/ SPICE，来自综合后的门级网表）**比**。

比不是比字符串，是比两张图的等价性：器件集合是否一一对应（类型、$W/L$、并联个数 $m$），网与网的对应关系是否同构。失败报告只有三类：

| 类型 | 版图上发生了什么 |
| --- | --- |
| short | 两条本该分开的网，在版图里被一块金属连上了 |
| open | 一条本该连通的网，中间少了一段（通常是漏打的 via） |
| device mismatch | 器件数量或参数不符：多一个、少一个、$W/L$ 或 $m$ 不对 |

要提醒一句：**LVS 干净不等于电路对**。它保证的是「版图 = 网表」，网表本身错（综合错、约束没写、库选错）它一个字都不会报。

### 三者的对照

| | DRC | LVS | PEX |
| --- | --- | --- | --- |
| 问的问题 | 形状造不造得出来 | 连接是不是我要的那个 | 等于多少 R、C |
| 输入 | GDSII + rule deck | GDSII + 原始网表 | 干净 GDSII + 工艺文件 |
| 判据 | 尺寸 / 密度 / 天线 / 闩锁，阈值随 PDK | 器件集合与网对应关系等价 | 没有判据，输出是连续量 |
| 输出 | 违例清单（层、坐标、规则号） | 差异报告（short / open / 器件不符） | SPEF |
| 失败之后 | 改版图，重跑 DRC | 改版图或改网表，两边都重跑 | 改工艺文件或模型；几何一变必须重跑 |

三者是三条独立的证据，谁也不能顶替谁：DRC 过了不代表连对了，LVS 过了不代表 RC 准，RC 准了也不代表这些形状造得出来。签核要求三份证据同时成立，而且**针对同一版 GDS**——这也是 ECO 之后三样必须一起重跑的原因。

!!! note "参考项目：RustEDA 里这三件事各是一个模块"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) 是一个纯 Rust 的 RTL → GDS 开源套件，把这三步拆成了独立模块：RustDRC（GDS / OASIS → 违例）、RustLVS（GDS 对 CDL / SPICE 的器件比对）、RustRCX（GDS → SPEF / SPICE）。它的规则口径值得记下来：同一份 PDK 的 DRC 不是一个数字，而是四类规则集的合集——IHP SG13G2 标准档共 148 条（main 103、antenna 28、density 15、latch-up 2），最大档 668 条；SKY130A 97 条；GF180MCU D 103 条。仓库自己也写明：这些条数只是 rule deck（PDK 给的规则文件集）的条目数，既不等于覆盖率，也不等于与代工厂 runset 的一致性。所以「DRC 通过」永远要带三个限定：哪个 PDK、哪一档、跑了哪些规则集。

<figure markdown>
  ![寄生提取：从版图几何到寄生网表](../assets/figures/pex/pex-01-geometry-to-rc.webp)
  <figcaption markdown="1">提取只做翻译：把版图里的金属与介质几何，按工艺层的电学规则算成 R、C 与耦合电容，输出一张寄生网表。</figcaption>
</figure>

- 电阻按方块电阻乘长宽比，电容由面积、边缘与相邻线间距三部分查表得到。
- 输出是 SPEF 这类寄生网表（`R1 net1 net2 12.4`、`C1 net3 0.003p`），交给后仿真、时序与功耗分析。
- 它不判断图形是否违规（那是 DRC），也不判断连接是否与网表一致（那是 LVS）。

## 边界：它不是什么

| 概念 | 输入 | 输出 | 回答的问题 |
| --- | --- | --- | --- |
| 寄生提取 | 几何 + 工艺文件 | SPEF（每根网的 RC） | 这些图形在电学上等于多少电阻与电容 |
| STA | 网表 + Liberty + SDC + SPEF | slack | 按时序图累加，这条路径来不来得及 |

提取不判断图形是否违规（那是上一节的 DRC），也不判断连接是否与网表一致（那是 LVS），更不算 slack（那是 STA）。它只提供 STA 需要的那一块——每条弧的 RC。

因此它是签核链条的第一环：**提取 → STA → 功耗 → SI → EM-IR**。第一环错了，后面每一项都会给出漂亮而错误的结论。这也是「流程内 slack 为 +0.05 ns 不代表签核能过」的原因之一。

## FPGA 为什么没有 PEX

FPGA 的布线资源在出厂时就固定下来了：哪条 pip（programmable interconnect point，FPGA 里可编程的连接点）连哪个 switch box、这段走线有多少延迟，全部预先表征好，工具只查表。没有「每设计不同的几何」，也就没有几何需要翻译成 RC——时序分析直接读预表征的延迟表。

代价是精度由厂商决定、你无法干预：延迟表是典型值加保守余量，真实芯片上的偏差只能靠时序余量吸收。这条路径见 [4.1 FPGA 与 ASIC](../fpga/fpga-basics/01-inside.md)。

<figure markdown>
  ![寄生提取的三种精度](../assets/figures/pex/pex-02-three-accuracies.webp)
  <figcaption markdown="1">同一份寄生有三种精度：快速估算、版图提取、硅验证提取，用途依次是迭代、收敛与签核。</figcaption>
</figure>

- 提取三件东西：线电阻 $R$（方块电阻乘长宽比）、线间耦合电容 $C_c$（来自相邻线与上下层）、对衬底电容 $C_g$。
- 布局阶段用快速估算，详细布线后用版图提取做时序收敛，最终签核用与实测校准的硅验证提取。
- 签核要确认三件事：RC 缩放系数按代工厂建议、耦合电容参与串扰计算、提取网表与布线数据是同一个版本。

## 下一步

提取是「几何 → 电学」的翻译，翻译之后才有资格谈时序：签核 STA 怎么用这份 SPEF、要看哪些 corner 与判据，见 [3.5 签核与交付](signoff/01-two-stages.md)；这份 SPEF 在布线阶段是怎么被几何决定的，见 [3.4 布线](routing/01-problem.md)。

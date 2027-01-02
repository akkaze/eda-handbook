---
title: "签核：物理侧 Physical Signoff"
description: "GDSII 导出、XOR、天线、DRC、LVS、ERC/PERC、LEC 与 DFM 八项物理检查的输入、判据与失败后果，以及每项常用的工具。"
---

# 签核：物理侧 Physical Signoff

物理侧在导出的 GDSII（送厂的版图二进制格式）上跑。同一份几何，DRC 问「能不能造」，LVS 问「是不是同一个电路」，ERC/PERC 问「上电会不会挂」，DFM 问「能造出多少」。下面按顺序走一遍，每项给出输入、判据与红的后果。

## 7 GDSII Stream Out

把最终的版图写出成 GDSII（或 OASIS，同类的版图二进制格式）。这一份文件是唯一的「物理真相」，后面所有检查都对着它跑。稳妥做法是用两套工具交叉导出（例如 Magic 与 KLayout），再比对两次输出是否一致——写出环节的 bug 比检查环节的 bug 更难发现。

## 8 XOR

把本次 GDS 与上一版做异或，差异应该只剩「预期内的 fill 与 ECO 改动」。XOR 是低成本的自查：它能抓到导出时意外丢失的图形、被工具悄悄删掉的连线，以及误改的单元。

<figure markdown>
  ![XOR 检查：两版 GDS 逐层布尔异或](../../assets/figures/signoff/signoff-10-xor.webp)
  <figcaption markdown="1">把两版 GDS 逐层做布尔异或，输出的是差异图形——XOR 看的是图，不是报告结论。</figcaption>
</figure>

- 比什么：导出 GDSII 对布线器 GDSII（确认 fill、tap 插入没动到电路）；重启后对重启前（确认工具可复现）；ECO 前后（确认改动只落在预期区域）。
- 判据：差异只允许出现在白名单层（fill、tapcell、welltap 一类只为工艺而放的填充与阱接触单元）；信号线、电源环、单元摆放出现差异即为红项。
- 失败后果：未确认的差异可能意味着电路被悄悄改动，后续 DRC / LVS 全绿也不可信。

## 9 天线检查

长金属在等离子刻蚀过程中会积累电荷，电荷无处释放就击穿栅氧，形成不可恢复的损伤。判据是天线比值（金属面积与所连栅氧面积之比）不超规则；超了就插 antenna diode（反偏二极管，把积累的电荷就近泄放到衬底）把电荷引走，或者跳到更高层金属、打断长段。

## 10 DRC

用 Foundry 完整的 rule deck 跑：最小线宽、间距、enclosure（包围）、density（密度）、double patterning coloring（双重曝光着色）等。判据是**零违例**；确实无法修的，需要 waiver 并得到 Foundry 书面认可，而不是自己忽略。

## 11 LVS

LVS（layout versus schematic）做的是**图同构**判断。一边是从版图提取出的晶体管级网表（器件 + 连接 + 参数），另一边是综合/布线用的源网表。工具要判断：这两张图是否是同一张图，只是节点编号不同。

形式化地说，存在一个双射 $f$，把版图侧节点一一映到原理图侧节点，并且边的连接关系保持不变：

$$\exists\, f:\;V_{L}\to V_{S}\ \text{双射},\quad
(u,v)\in E_{L}\iff\bigl(f(u),f(v)\bigr)\in E_{S}$$

同时器件参数要对得上（晶体管宽长比、并联个数等在容差内相等）。实际工具会先按器件类型分组、按连接度数剪枝，再做子图匹配；报告里的「mismatch」通常指某个节点没有对应物，或某条边多/少了一条。常见违例是 open（该连的没连）、short（不该连的连上了）、device mismatch（器件类型或尺寸不符）、port swap（端口顺序接反）。

!!! note "为什么 LVS 常常报「假错」"
    电源地网络、dummy 器件（不承担电路功能、只为工艺与匹配而放的器件）、衬底接触在两侧的表示方式不同，工具需要用 setup 文件告诉它「忽略这些」。所以 LVS 的 setup 文件（`netgen` 的 `.tcl`）和 DRC 的规则文件一样，是签核流程的一部分，不能随手改。

## 12 ERC / PERC

ERC（electrical rule check，电气规则检查）与 PERC（programmable electrical rule check，可编程可靠性规则检查）：悬浮栅（floating gate）、ESD（electrostatic discharge，静电放电）通路是否完整、latch-up（闩锁）的 guard ring（保护环，围在器件四周的衬底接触环）与衬底接触是否到位、天线规则是否在整链上成立。它们不改变功能，但决定芯片上电会不会挂、用几年会不会坏。

<figure markdown>
  ![ERC 与 PERC：连接是否合理](../../assets/figures/signoff/signoff-11-erc-perc.webp)
  <figcaption markdown="1">DRC 管几何尺寸，ERC 管电连接是否合理，PERC 管项目自定义的排布约束——三者都不能省。</figcaption>
</figure>

- ERC 看：输入悬空、输出短路、多驱动冲突、衬底与电源地通路是否成立、未连接引脚与浮空节点。
- PERC（programmable electrical rule check）允许项目自己写规则，例如某些单元不许相邻、某些网络不许跨区。
- 失败后果：悬空输入带来漏电与不确定电平，驱动冲突带来短路电流与烧毁风险。

## 13 形式化等价 LEC

ECO、重综合、时钟树优化之后，网表已经和原始 RTL 不是逐行对应的了。LEC（logic equivalence check，工具如 Conformal、Formality、EQY）用形式化方法证明「新旧两份网表在逻辑上逐点等价」，防止 ECO 引入未察觉的功能偏差。

## 14 DFM / Yield

DFM（design for manufacturing，可制造性设计）的最后一层：金属密度是否均匀、CMP（chemical mechanical polishing，化学机械抛光）之后会不会碟形凹陷、关键过孔是否做了冗余（via redundancy）、推荐规则（recommended rules）尽量满足。它不产生违例清单，只影响良率。

## 15 项对照：输入、判据、失败后果

<figure markdown>
  ![签核项对照表](../../assets/figures/signoff/signoff-03-check-matrix.webp)
  <figcaption markdown="1">每一项检查的输入、典型判据与失败后果压在一张速查表里。任何一项红都回到 ECO 修改，然后重新提取并重跑 STA，全绿才导出最终 GDSII；最下面一行点明了 FPGA 流程为什么没有这条链。</figcaption>
</figure>

<figure markdown>
  ![LVS：版图提取网表与原理图网表的同构比对](../../assets/figures/signoff/signoff-04-lvs.webp)
  <figcaption markdown="1">LVS 比的是连接关系而不是几何形状：版图画成什么样不重要，连出来的电路必须和原理图一致。</figcaption>
</figure>

- 先从版图提取「器件 + 连线」（poly、diffusion、contact、metal 与层次关系），得到版图网表。
- 再与原理图网表做同构比对：器件类型、尺寸、拓扑连接必须一一对应。
- 结果只有两种：MATCH，或 MISMATCH（短路、开路、器件缺失、尺寸不符）——每一条都要回版图改。

## 检查项与典型工具

| 检查 | 典型工具 | 失败后果 |
| --- | --- | --- |
| 寄生提取 RCX/PEX | StarRC、Quantus、Calibre xACT、OpenRCX | 后续所有电学结论失去依据 |
| 签核 STA | PrimeTime、OpenSTA | 时序乐观，硅上跑不到目标频率 |
| 信号完整性 SI | PrimeTime SI、Tempus | 串扰余量被侵蚀，出现随机逻辑错误 |
| 功耗 | PrimePower、Joules | 封装与散热选型不成立 |
| IR drop | RedHawk、Voltus | 局部电压塌陷，功能错误 |
| EM | RedHawk、Voltus | 金属线或过孔长期断裂 |
| DRC | Calibre、KLayout | 晶圆厂拒收或良率归零 |
| LVS | Calibre、Netgen | 版图与电路不一致，直接废片 |
| ERC / PERC | Calibre PERC | 上电即损坏或寿命不足 |
| LEC | Conformal、Formality、EQY | ECO 引入未察觉的功能偏差 |
| DFM / Yield | 各家的 DFM deck | 良率下降 |

<figure markdown>
  ![物理验证的三项清零](../../assets/figures/signoff/signoff-07-physical-verify.webp)
  <figcaption markdown="1">DRC 看几何、LVS 看电路、PEX 把寄生交回时序，三项都清零才具备流片条件。</figcaption>
</figure>

- DRC：线宽、间距、包围、密度、天线效应，不过则图形无法被工艺忠实印出。
- LVS：比对器件类型、尺寸与连接关系，不过说明版图与电路图不是同一个电路。
- PEX：输出 R 与 C 的网表，供时序与功耗分析使用。

## 下一步

全部清零之后还有人工复核与交付打包，见 [3.5.4 交付清单与最后复核](04-handoff.md)。

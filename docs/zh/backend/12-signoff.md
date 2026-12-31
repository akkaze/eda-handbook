---
title: 签核与交付
description: 签核不是一步而是一整套流片准入检查：Signoff Prep（RCX、MCMM STA、SI、功耗、IR drop、EM）与 Physical Signoff（GDS、XOR、天线、DRC、LVS、ERC/PERC、LEC、DFM），以及一份可以交给晶圆厂的交付清单。
---

# 签核与交付

布线结束时工具会说「0 违例」，但这句话的可信度有限：它用的是自己的简化模型、自己关心的那部分规则。签核（signoff）是另外一套独立流程，用更准的模型把同样的检查重做一遍。

更准确地说，签核不是一个动作，而是流片前的一整套准入检查，分两段：**Signoff Prep（电学）** 在详细布线与 metal fill 之后跑，回答「这块电路在真实寄生、真实工艺角下还成立吗」；**Physical Signoff（物理）** 在导出的 GDSII 上跑，回答「这份版图能不能造」。两段全绿，才允许导出最终 GDSII 送厂。

任何一项红，唯一体面的出路是 ECO（engineering change order，工程变更）：回到设计里改一版，重新提取、重新跑一遍。所以签核几乎从不一次通过。

## 两段签核的分工

<figure markdown>
  ![两段式签核流程](../assets/figures/signoff/signoff-01-two-stage-flow.webp)
  <figcaption markdown="1">上半段是电学侧：RCX → 签核 STA（MCMM）→ SI → 功耗 → IR Drop → EM，任一项红就回到 ECO，改完重新提取并重跑 STA。下半段是物理侧：GDSII 流出 → XOR → 天线 → DRC → LVS → ERC/PERC → LEC → DFM/Yield，最后过一遍人工的 Tapeout Checklist。两段串行，电学全绿才进物理。</figcaption>
</figure>

| 阶段 | 何时跑 | 输入 | 回答的问题 | 红项的处理 |
| --- | --- | --- | --- | --- |
| Signoff Prep（电学） | 详细布线 + metal fill 之后 | SPEF + Liberty + SDC + 门级网表 | 时序、功耗、供电在真实模型下是否成立 | 改网表或改布线，然后重新提取、重跑 STA |
| Physical Signoff（物理） | GDSII 导出之后 | GDSII + Foundry 完整 rule deck | 这些几何与连接能不能被制造出来 | 改版图（fill、diode、间距、stub），重跑 DRC/LVS 再导出 |

## 为什么流程内「0 违例」不算数

流程内的检查是「过程中的估算」：布线器要跑得快，所以它用简化的 RC、抽样的规则、单角度的时序。签核工具不追求快，追求准——全规则 DRC、图形级 LVS、多 corner STA、场求解器级寄生提取。

<figure markdown>
  ![签核的检查骨架](../assets/figures/fig-signoff.svg)
  <figcaption markdown="1">这张图只画了最小集：DRC、LVS、STA、RCX 反标、IR drop 与天线，各自回答一个「能不能流片」的问题，右边只有两条出路——回去做 ECO，或打成 tapeout 包。真实签核在这六项之外还有 XOR、ERC/PERC、LEC、DFM 等，见下文十五项。</figcaption>
</figure>

这个差别不是「精度高一点」，而是乘出来的：签核要跑多少份报告，等于 corner 数乘检查数乘模式数。

$$\text{#reports}\approx \#\text{corners}\times\#\text{checks}\times\#\text{modes}$$

corner 是工艺/电压/温度的组合，mode 是功能模式（正常、测试、低功耗）。一个中等项目十几份时序报告是常态，这也是为什么签核要有脚本化流程与统一的报告命名。

<figure markdown>
  ![签核要回答的五件事](../assets/figures/signoff/signoff-05-five-questions.webp)
  <figcaption markdown="1">签核不是跑完几个 report，而是对五类指标同时成立负责。</figcaption>
</figure>

- 五问：时序（各 corner 的 slack）、功耗与 IR Drop、物理验证（DRC/LVS 清零）、寄生参数（RC 是否与硅一致）、DFM 与良率。
- 三个前提：数据一致（同一套网表/寄生/约束）、corner 齐全、可复现（脚本化并可追溯）。
- 签核不是终点：任一指标不过，就回到实现阶段修改，再收敛一轮。

## 几何冻结：先把 Fill 与 Decap 落地

签核的第一件事不是跑检查，而是把版图「定稿」：

1. **Fill Cell / Decap 插入**：空白区域塞满填充单元与去耦电容，让 well 与电源轨在整片上有连续路径，让 CMP 的金属密度在各处均匀。这一步做完，几何就冻结了——之后再改功能，前面所有步骤都要跟着重来。
2. **metal fill 会改变电容**：填充图形与信号线之间有耦合，填完之后寄生会变，所以提取必须放在 fill 之后。

顺序搞反（先提取、后填 fill）是新手流程里最常见的一处系统性错误：报告会很好看，但它们描述的是另一份版图。

<figure markdown>
  ![Fill 与 Decap：空白区填金属虚片与去耦电容](../assets/figures/signoff/signoff-09-fill-decap.webp)
  <figcaption markdown="1">填充不是「把空白涂满」，而是同时满足两项工艺约束：金属密度与供电稳定性。</figcaption>
</figure>

- metal fill（金属虚片）不连任何网络，只为让各层金属密度落进 CMP 要求的窗口；密度不足会研磨不均、金属厚度漂移，电阻跟着变。
- Fill Cell / decap 落在空白区的单元位置上：decap 提供就近电荷储备，压住电源纹波与动态 IR drop。
- 插入时机在详细布线之后、导出 GDSII 之前；顺序颠倒（先提取后填充）会让报告描述的是另一份版图。
- 填充会改变寄生与密度，插完必须重跑 RCX → STA → DRC。

## Signoff Prep：电学侧

签核不接受「流程内对象」，只接受文件。四项输入缺一或版本不配套，报告都不可信——用 `tt` 的 `.lib` 去解释 `ss` 的 SPEF，得到的 slack 毫无意义。

- 版图：`write_gds` 或 `def2gds` 把 DEF 里的单元坐标与布线结果展开成完整 GDS；
- 网表：布线后的门级网表（可以带延迟信息，但 LVS 只用拓扑与器件参数）；
- 寄生：RCX 输出的 SPEF；
- 约束与库：SDC 与对应 corner 的 `.lib`。

### 1 寄生提取 RCX / PEX

从版图几何算出每根网的 R 与 C，写成标准格式 SPEF。工具是 StarRC、Quantus、Calibre xACT、OpenRCX 一类，按 RC corner 出多份——Cworst、Cbest、RCworst、RCbest、Typical——供 STA 逐角反标。提取是整条电学签核链条的第一环：它错了，后面每一项都错。原理与精度分层见 [3.6 寄生提取（PEX）](17-pex.md)。
```text
版图 (GDS/DEF) ──RCX/PEX──▶ SPEF ──read_spef──▶ STA ──▶ slack

```

**为什么签核 STA 与 PnR 内部的 STA 结果不同**，有三个原因，缺一不可：

1. **提取精度**：流程内常用估算公式（按面积/周长折算），签核用场求解器或更细的 RC 表；
2. **corner 覆盖**：签核要跑全部工艺角与温度电压组合，流程内往往只跑一两个；
3. **OCV 设置**：signoff 的 derate、AOCV/POCV 表更保守，也可能更精细，两边数字不可直接比较。

因此「流程内 slack 为 +0.05 ns」并不代表签核也过，通常要留出余量。

### 2 签核 STA（MCMM）

签核 STA 与流程内 STA 的区别不在「用哪条命令」而在覆盖面：MCMM（multi-corner multi-mode）要求每个 corner 与每个模式都有一条自己的时序视图，且各视图的 setup/hold 同时干净。

| 检查 | 最坏 corner | 为什么 |
| --- | --- | --- |
| setup | 慢角 SS、低压、高温 | 单元与线都变慢，data path 变长，周期不变 |
| hold | 快角 FF、高压、低温 | 数据来得太快，抢在时钟沿之后仍在变化 |

判据分两类：时序看 WNS / TNS（两个都为 0 才算干净），电气规则看 max transition、max capacitance、max fanout 三类 DRV 是否越限。片上偏差的 derate 怎么加、加多少，见 [3.7 OCV：片上变异](18-ocv.md)。

### 3 信号完整性 SI

把带**耦合电容**的 SPEF 与翻转活动率一起喂进去，算两件事：耦合噪声引起的 delta delay（某一根邻线翻转，让这根线的延迟忽长忽短），以及 glitch（毛刺，可能被下游触发器误采）。判据不是「零」，而是串扰增量在预留的余量之内、且没有致命毛刺——所以时序预算里要提前留出 SI 的那一份。

### 4 功耗

工具是 PrimePower、Joules 一类，输入是网表加 VCD/SAIF 活动率，输出三项分开报：internal（短路与充放电）、switching（连线电容翻转）、leakage（静态漏电）。三项分别对预算，任何一项超了，封装与散热选型就不成立。

### 5 静态与动态 IR Drop

金属网格有电阻，电流流过就掉压。单元拿到的 $V_{DD}$ 比标称低，延迟变大，严重时触发器直接失效。判定看「最差节点掉了多少百分比」：

| 类型 | 激励 | 常见判据 |
| --- | --- | --- |
| 静态 IR drop | 平均电流 | 压降 < 5% $V_{DD}$ |
| 动态 IR drop | 最坏开关窗口的瞬态波形 | 瞬时压降 < 10% $V_{DD}$ |

### 6 电迁移 EM

**EM（电迁移）** 与 IR drop 常被合称「功耗完整性」，但失效机理完全不同：电流密度过大时，金属原子被电子流推着迁移，长期运行后形成空洞或小丘，最终断路或短路。两者共用一条电流密度的判断式：

$$J=\frac{I}{W\cdot T}\le J_{\max}(T,\text{duty})$$

$W$ 是线宽、$T$ 是金属厚度，$J_{\max}$ 随温度与电流占空比下降。所以电源网格的宽度不是「越粗越安全就不用算」——温度一升，允许的电流密度就变小，签核必须在最坏温度下检查。判据是十年寿命限值：金属线、过孔分别对各自的限值。

### ECO：红项的唯一出路

任何一项红，都不是「记一笔继续走」，而是回到设计里改：插 buffer、加电源 strap、加 decap、加宽金属（metal widening），改完重新提取寄生、重跑 STA 与功耗/IR/EM，直到全绿。

<figure markdown>
  ![插缓冲器隔离负载](../assets/figures/signoff/signoff-02-buffer-eco.webp)
  <figcaption markdown="1">ECO 里最常用的动作是插 buffer：前级只需驱动一个输入，把大负载挡在 buffer 后面，边沿变陡、到达时间提前。代价是面积、功耗，以及一个新的缓冲器本身也要被算进时钟与数据路径的延迟里。</figcaption>
</figure>

!!! warning "ECO 之后必须重跑提取"
    ECO 改了金属，几何就变了，之前那份 SPEF 已经过期。直接改完就报「修好了」，等于用旧地图找新路——必须重新提取、重跑 STA，全绿之后才能导出。

<figure markdown>
  ![功耗与 IR Drop 会反打时序](../assets/figures/signoff/signoff-06-ir-drop.webp)
  <figcaption markdown="1">IR Drop 与电压降会反过来打时序：电压低 → 单元变慢 → setup 违例 → 修时序又增加翻转与功耗。</figcaption>
</figure>

- 静态压降由平均电流决定，反映供电网络本身的电阻；动态压降由瞬时大电流决定，出现在时钟跳变、模块同时翻转时。
- 分析要盯三处：power grid 的电阻与通孔数量、封装与板级供电的压降、温度与漏电的相互影响。
- 所以 IR Drop 与时序互为因果，必须一起收敛，不能先修完一个再修另一个。

<figure markdown>
  ![ECO 循环：定位违例、改网表或布线、重新提取](../assets/figures/signoff/signoff-12-eco-loop.webp)
  <figcaption markdown="1">一轮 ECO 就是一个闭环：定位违例 → 改网表或布线 → 重新提取 RC → 重跑 STA，仍红则再循环。</figcaption>
</figure>

- 什么时候用：时序违例（换驱动、插 buffer、调尺寸）、DRC 与天线红项（局部改线、跳线）、LVS 不一致（补连接、删多余器件）。
- 两类改法：功能型 ECO 改逻辑，必须过 LEC 等价检查；物理型 ECO 只动布局布线，逻辑不变。
- 代价：越晚返工越贵，一轮 ECO 意味着重新提取、重跑全套签核。
- 原则：改动只落在预期区域，改完用 XOR 确认没有波及别处。

## Physical Signoff：物理侧

### 7 GDSII Stream Out

把最终的版图写出成 GDSII（或 OASIS）。这一份文件是唯一的「物理真相」，后面所有检查都对着它跑。稳妥做法是用两套工具交叉导出（例如 Magic 与 KLayout），再比对两次输出是否一致——写出环节的 bug 比检查环节的 bug 更难发现。

### 8 XOR

把本次 GDS 与上一版做异或，差异应该只剩「预期内的 fill 与 ECO 改动」。XOR 是低成本的自查：它能抓到导出时意外丢失的图形、被工具悄悄删掉的连线，以及误改的单元。

<figure markdown>
  ![XOR 检查：两版 GDS 逐层布尔异或](../assets/figures/signoff/signoff-10-xor.webp)
  <figcaption markdown="1">把两版 GDS 逐层做布尔异或，输出的是差异图形——XOR 看的是图，不是报告结论。</figcaption>
</figure>

- 比什么：导出 GDSII 对布线器 GDSII（确认 fill、tap 插入没动到电路）；重启后对重启前（确认工具可复现）；ECO 前后（确认改动只落在预期区域）。
- 判据：差异只允许出现在白名单层（fill、tapcell、welltap）；信号线、电源环、单元摆放出现差异即为红项。
- 失败后果：未确认的差异可能意味着电路被悄悄改动，后续 DRC / LVS 全绿也不可信。

### 9 天线检查

长金属在等离子刻蚀过程中会积累电荷，电荷无处释放就击穿栅氧，形成不可恢复的损伤。判据是天线比值（金属面积与所连栅氧面积之比）不超规则；超了就插 antenna diode 把电荷引走，或者跳到更高层金属、打断长段。

### 10 DRC

用 Foundry 完整的 rule deck 跑：最小线宽、间距、enclosure（包围）、density（密度）、double patterning coloring（双重曝光着色）等。判据是**零违例**；确实无法修的，需要 waiver 并得到 Foundry 书面认可，而不是自己忽略。

### 11 LVS

LVS（layout versus schematic）做的是**图同构**判断。一边是从版图提取出的晶体管级网表（器件 + 连接 + 参数），另一边是综合/布线用的源网表。工具要判断：这两张图是否是同一张图，只是节点编号不同。

形式化地说，存在一个双射 $f$，把版图侧节点一一映到原理图侧节点，并且边的连接关系保持不变：

$$\exists\, f:\;V_{L}\to V_{S}\ \text{双射},\quad
(u,v)\in E_{L}\iff\bigl(f(u),f(v)\bigr)\in E_{S}$$

同时器件参数要对得上（晶体管宽长比、并联个数等在容差内相等）。实际工具会先按器件类型分组、按连接度数剪枝，再做子图匹配；报告里的「mismatch」通常指某个节点没有对应物，或某条边多/少了一条。常见违例是 open（该连的没连）、short（不该连的连上了）、device mismatch（器件类型或尺寸不符）、port swap（端口顺序接反）。

!!! note "为什么 LVS 常常报「假错」"
    电源地网络、dummy 器件、衬底接触在两侧的表示方式不同，工具需要用 setup 文件告诉它「忽略这些」。所以 LVS 的 setup 文件（`netgen` 的 `.tcl`）和 DRC 的规则文件一样，是签核流程的一部分，不能随手改。

### 12 ERC / PERC

电气规则与可靠性规则：悬浮栅（floating gate）、ESD 通路是否完整、latch-up 的 guard ring 与衬底接触是否到位、天线规则是否在整链上成立。它们不改变功能，但决定芯片上电会不会挂、用几年会不会坏。

<figure markdown>
  ![ERC 与 PERC：连接是否合理](../assets/figures/signoff/signoff-11-erc-perc.webp)
  <figcaption markdown="1">DRC 管几何尺寸，ERC 管电连接是否合理，PERC 管项目自定义的排布约束——三者都不能省。</figcaption>
</figure>

- ERC 看：输入悬空、输出短路、多驱动冲突、衬底与电源地通路是否成立、未连接引脚与浮空节点。
- PERC（programmable electrical rule check）允许项目自己写规则，例如某些单元不许相邻、某些网络不许跨区。
- 失败后果：悬空输入带来漏电与不确定电平，驱动冲突带来短路电流与烧毁风险。

### 13 形式化等价 LEC

ECO、重综合、时钟树优化之后，网表已经和原始 RTL 不是逐行对应的了。LEC（logic equivalence check，工具如 Conformal、Formality、EQY）用形式化方法证明「新旧两份网表在逻辑上逐点等价」，防止 ECO 引入未察觉的功能偏差。

### 14 DFM / Yield

面向可制造性的最后一层：金属密度是否均匀、CMP 之后会不会碟形凹陷、关键过孔是否做了冗余（via redundancy）、推荐规则（recommended rules）尽量满足。它不产生违例清单，只影响良率。

### 15 项对照：输入、判据、失败后果

<figure markdown>
  ![签核项对照表](../assets/figures/signoff/signoff-03-check-matrix.webp)
  <figcaption markdown="1">每一项检查的输入、典型判据与失败后果压在一张速查表里。任何一项红都回到 ECO 修改，然后重新提取并重跑 STA，全绿才导出最终 GDSII；最下面一行点明了 FPGA 流程为什么没有这条链。</figcaption>
</figure>

<figure markdown>
  ![LVS：版图提取网表与原理图网表的同构比对](../assets/figures/signoff/signoff-04-lvs.webp)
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
  ![物理验证的三项清零](../assets/figures/signoff/signoff-07-physical-verify.webp)
  <figcaption markdown="1">DRC 看几何、LVS 看电路、PEX 把寄生交回时序，三项都清零才具备流片条件。</figcaption>
</figure>

- DRC：线宽、间距、包围、密度、天线效应，不过则图形无法被工艺忠实印出。
- LVS：比对器件类型、尺寸与连接关系，不过说明版图与电路图不是同一个电路。
- PEX：输出 R 与 C 的网表，供时序与功耗分析使用。

## 一张图记住顺序
```text
布线完成
  └─ Fill / Decap 插入（几何冻结）
      └─ RCX / PEX ──▶ SPEF（按 RC corner）
          └─ 签核 STA（MCMM）──▶ SI ──▶ 功耗 ──▶ IR Drop ──▶ EM
                                    │
                          任一项红 ──┴──▶ ECO（buffer/strap/decap/加宽）──▶ 回到 RCX
                                    │
                              电学全绿
                                    ▼
          GDSII 流出 ──▶ XOR ──▶ 天线 ──▶ DRC ──▶ LVS ──▶ ERC/PERC ──▶ LEC ──▶ DFM/Yield
                                    │
                              Tapeout Checklist（人工复核）
                                    ▼
                                 Tapeout

```

顺序里有两处不能调换：Fill 必须在提取之前，LEC 必须在 DRC 与 LVS 之后（LEC 用的是网表，不是版图，但它要证明的是「最终这份网表」）。

## Tapeout Checklist（人工复核）

工具全绿之后还有一遍人看的东西，因为工具只回答「规则有没有过」，不回答「交付是不是对的」：

- **版本号对齐**：RTL / 网表 / Liberty / LEF / rule deck / EDA 工具版本，全部记在交付记录里，缺一项就说不清这份 GDS 是哪套输入生成的；
- **RC tech file 与 SPEF**：tech file 与该工艺一致，SPEF 覆盖全部 corner、无 short、反标时没有 warning；
- **STA log**：没有 unconstrained path、没有异常 silence，SPEF 反标成功（log 里能看到读取的网数）；
- **IR / EM log**：没有遗漏的电源域，toggle rate 与 spec 相符（活动率填错，功耗与 IR 结论一起错）；
- **DRC waiver**：每一条都有 Foundry 的书面确认，与 waiver 文件一一对应；
- **LVS soft check**：结果与预期一致（soft check 会放行一些「已知可接受」的差异，放行的理由要写下来）；
- **特殊 IP 的 vendor checklist**：SRAM、PLL、IO、模拟模块各有自己的交付要求，逐条对照。

<figure markdown>
  ![DFM 与良率](../assets/figures/signoff/signoff-08-dfm-yield.webp)
  <figcaption markdown="1">DFM 处理的是概率问题而不是规则问题：DRC 清零只代表不违规，不代表每一颗芯片都能用。</figcaption>
</figure>

- 四个良率杀手：天线效应、金属密度不足（CMP 不均）、窄缺口与窄线条（光刻断线）、密集通孔（电阻偏高、可靠性下降）。
- 三条补救：插二极管或跳线泄放电荷、加 dummy 金属补齐密度、加宽关键线条并增加冗余通孔。
- 良率随缺陷密度与 die 面积下降——die 越大，良率越低。

<figure markdown>
  ![Tapeout Checklist：全绿之后的人工复核](../assets/figures/signoff/signoff-13-tapeout-checklist.webp)
  <figcaption markdown="1">工具只查它知道的规则，封装、版本、交付对象与边界条件要靠人核对。</figcaption>
</figure>

- 清单含：GDSII 版本与 checksum、DRC/LVS 清零并归档、各 corner slack 全正、IR drop 与 EM 在预算内、天线与 XOR 逐项确认、电源地 pad 与封装引脚一致、金属密度与 fill 覆盖达标、LEC 通过，以及流片相关方书面确认。
- 核对重点：数据一致（同一套网表、寄生、约束）、corner 齐全（工艺电压温度与模式无遗漏）、可复现（脚本化、结果可追溯）。
- 交付清单：最终 GDSII、网表、约束、时序与物理验证报告、版图说明。

## 交付清单

签核通过后打包交给晶圆厂或下游团队，一份完整交付通常包含：

| 交付物 | 内容 | 备注 |
| --- | --- | --- |
| GDSII / OASIS | 完整版图 | 唯一的「物理真相」 |
| 门级网表 | `.v` | 与 GDS 一一对应，供 LVS 复核 |
| `.lib` / `.lef` | 时序模型与抽象视图 | 供上层集成使用 |
| SPEF | 寄生参数 | 供系统级 STA 复算 |
| SDC | 约束 | 与时序报告配套 |
| 报告集 | DRC/LVS/STA/IR/EM/antenna | 每份都要有工具版本与 corner |
| README / 版本记录 | 芯片名、工艺、面积、频率、已知问题 | 半年后你会感谢自己 |

## 跑一遍签核
```bash
# 1. DRC：用 KLayout 批处理跑规则脚本；期望最后打印 "no errors" 或违例数为 0
#    规则文件路径随 PDK 版本变化，先用 ls 确认
klayout -b -r "$PDK_ROOT/sky130A/libs.tech/klayout/drc/sky130A.lydrc" \
        -rd input=layout.gds -rd report=drc.lyrdb

# 2. LVS：版图提取网表 vs 源网表；期望输出 "Circuits match uniquely"
#    两个 .spice 文件与 setup 脚本的名字按你的导出方式替换
netgen -batch lvs "layout.spice and_or" "netlist.spice and_or" \
       "$PDK_ROOT/sky130A/libs.tech/netgen/sky130A_setup.tcl" lvs.rpt

# 3. signoff STA：读 SPEF 后再报一次，脚本里含多 corner 与 OCV 设置
sta signoff.tcl     # 期望最后打印 worst slack >= 0 且 TNS = 0

# 4. 存档：把每份报告与工具版本一起留下
openroad -version > reports/tool_versions.txt

```

真实流程里这三步由脚本串联，参数从配置文件读入；上面把关键参数显式写出来，一是方便你替换，二是让你看清「签核依赖哪些输入」。

## 返工越晚越贵

同一个错误，在不同阶段发现的代价完全不同：布局阶段改一行脚本，几秒钟重跑；布线阶段可能要重跑几小时；流片之后要改掩膜，代价从「工时」变成「金钱 + 数月」；芯片回来才发现，代价是整批报废。

这就是为什么签核流程要独立于 PnR 工具，且不允许「我觉得应该没问题」。

!!! warning "签核不是走过场"
    把签核当成「最后点一下按钮」是项目里最常见的失误。签核报告必须有人读：违例是被修掉了，还是被 waive（豁免）掉了？waive 的理由有没有写进版本记录？这两件事决定了一颗芯片是「通过签核」还是「看起来通过签核」。

<figure markdown>
  ![后端时间都花在哪](../assets/figures/flow/flow-03-time-share.webp)
  <figcaption markdown="1">后端时间的大头在布局布线与时序收敛，签核占比小却最容易返工。</figcaption>
</figure>

- 示意占比：布局与布线 35%、时序优化与收敛 25%、物理验证（DRC/LVS）18%、寄生提取与仿真 14%、功耗与完整性签核 8%。
- 前两项合计六成——所以「跑得快」和「改得动」比「签核脚本多」更值钱（数字随项目与工艺变化，只作量级参考）。

## FPGA 与 nextpnr：没有这条链

把上面十五项搬到 FPGA 上，会有一大半无处落脚：布线资源出厂时已经固定并预先表征，所以没有「每设计不同的几何」，也就没有 PEX；没有掩膜，所以没有 DRC/LVS/GDSII；没有自建电源网格，所以没有 IR/EM。

nextpnr 意义上的「签核」只剩三件事：

1. **时序收敛**：`--freq` 指定的频率下 setup/hold 干净，报告里没有负 slack；
2. **资源与拥塞**：逻辑/寄存器/BRAM/DSP 不溢出，布线没有未布通的网络，拥塞报告没有异常；
3. **比特流生成**：`icepack`（iCE40）或 `ecppack`（ECP5）把布线结果打成可烧录的比特流，这一步相当于「交付」。

这条岔路本身值得单独走一遍，见 [4.1 FPGA 与 ASIC](../fpga/13-fpga-basics.md)。

## 下一步

这份清单里有两项值得单独展开：把几何变成电学模型的那一步，见 [3.6 寄生提取（PEX）](17-pex.md)；决定签核 STA 里那些 derate 从哪来的，见 [3.7 OCV：片上变异](18-ocv.md)。

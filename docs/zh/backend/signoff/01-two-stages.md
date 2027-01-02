---
title: "签核：两段分工与几何冻结"
description: "签核是电学与物理两段准入检查：为什么流程内「0 违例」不算数、几何冻结为什么要先插 Fill 与 Decap，以及整条签核链的先后顺序。"
---

# 签核：两段分工与几何冻结

布线结束时工具会说「0 违例」，但这句话的可信度有限：它用的是自己的简化模型、自己关心的那部分规则。签核（signoff）是另外一套独立流程，用更准的模型把同样的检查重做一遍。

更准确地说，签核不是一个动作，而是流片前的一整套准入检查，分两段：**Signoff Prep（电学）** 在详细布线与 metal fill 之后跑，回答「这块电路在真实寄生、真实工艺角下还成立吗」；**Physical Signoff（物理）** 在导出的 GDSII 上跑，回答「这份版图能不能造」。两段全绿，才允许导出最终 GDSII 送厂。

任何一项红，唯一体面的出路是 ECO（engineering change order，工程变更）：回到设计里改一版，重新提取、重新跑一遍。所以签核几乎从不一次通过。

## 两段签核的分工

<figure markdown>
  ![两段式签核流程](../../assets/figures/signoff/signoff-01-two-stage-flow.webp)
  <figcaption markdown="1">两段串行：电学全绿才进物理。</figcaption>
</figure>

- 电学侧六项：RCX（寄生提取，把版图算成每根网的电阻与电容）→ 签核 STA（MCMM，多工艺角多模式的时序分析）→ SI（signal integrity，信号完整性，主要看串扰）→ 功耗 → IR Drop（供电网络上的电压降）→ EM（electromigration，电迁移，大电流长期把金属原子推走）。
- 电学侧任一项红，唯一体面的出路是 ECO（engineering change order，工程变更单）：改网表或改布线的一版小改动，改完必须重新提取、重跑 STA。
- 物理侧八项：GDSII 流出（送厂的版图二进制交换格式）→ XOR（新旧版图的布尔比对，确认只改了该改的地方）→ 天线（antenna，制造中等离子体电荷积累击穿栅氧的检查）→ DRC（design rule check，几何规则检查）→ LVS（layout vs schematic，版图与网表是否一致）→ ERC/PERC（electrical rule check，电气规则检查及其可编程版本）→ LEC（logical equivalence check，逻辑等价检查）→ DFM/Yield（design for manufacturing，可制造性与良率）。
- 最后是人工复核：Tapeout Checklist 逐项签字，没有人签字的 GDSII 不会送厂。
- 两段串行而不是并行：物理侧检查的是最终那份 GDSII，所以电学侧必须先全绿。

| 阶段 | 何时跑 | 输入 | 回答的问题 | 红项的处理 |
| --- | --- | --- | --- | --- |
| Signoff Prep（电学） | 详细布线 + metal fill 之后 | SPEF（standard parasitic exchange format，寄生参数的标准文本格式）+ Liberty（单元时序功耗模型）+ SDC（时序约束文件）+ 门级网表 | 时序、功耗、供电在真实模型下是否成立 | 改网表或改布线，然后重新提取、重跑 STA |
| Physical Signoff（物理） | GDSII 导出之后 | GDSII + Foundry 完整 rule deck | 这些几何与连接能不能被制造出来 | 改版图（fill、diode、间距、stub 一类悬空短线），重跑 DRC/LVS 再导出 |

## 为什么流程内「0 违例」不算数

流程内的检查是「过程中的估算」：布线器要跑得快，所以它用简化的 RC、抽样的规则、单角度的时序。签核工具不追求快，追求准——全规则 DRC、图形级 LVS、多 corner STA、场求解器级寄生提取。

<figure markdown>
  ![签核的检查骨架](../../assets/figures/fig-signoff.svg)
  <figcaption markdown="1">最小集：六项检查、两条出路。</figcaption>
</figure>

- 真实签核在这六项之外还有 XOR、ERC/PERC、LEC、DFM 等，见 [3.5.3 物理签核](03-physical.md) 的十五项对照。

这个差别不是「精度高一点」，而是乘出来的：签核要跑多少份报告，等于 corner 数乘检查数乘模式数。

$$\text{#reports}\approx \#\text{corners}\times\#\text{checks}\times\#\text{modes}$$

corner 是工艺/电压/温度的组合，mode 是功能模式（正常、测试、低功耗）。一个中等项目十几份时序报告是常态，这也是为什么签核要有脚本化流程与统一的报告命名。

<figure markdown>
  ![签核要回答的五件事](../../assets/figures/signoff/signoff-05-five-questions.webp)
  <figcaption markdown="1">签核不是跑完几个 report，而是对五类指标同时成立负责。</figcaption>
</figure>

- 五问：时序（各 corner 的 slack）、功耗与 IR Drop、物理验证（DRC/LVS 清零）、寄生参数（RC 是否与硅一致）、DFM 与良率。
- 三个前提：数据一致（同一套网表/寄生/约束）、corner 齐全、可复现（脚本化并可追溯）。
- 签核不是终点：任一指标不过，就回到实现阶段修改，再收敛一轮。

## 几何冻结：先把 Fill 与 Decap 落地

签核的第一件事不是跑检查，而是把版图「定稿」：

1. **Fill Cell / Decap（decoupling capacitor，去耦电容，就近供电荷压住电源纹波）插入**：空白区域塞满填充单元与去耦电容，让 well 与电源轨在整片上有连续路径，让 CMP（chemical mechanical polishing，化学机械抛光，金属密度不均会磨得厚薄不一）的金属密度在各处均匀。这一步做完，几何就冻结了——之后再改功能，前面所有步骤都要跟着重来。
2. **metal fill 会改变电容**：填充图形与信号线之间有耦合，填完之后寄生会变，所以提取必须放在 fill 之后。

顺序搞反（先提取、后填 fill）是新手流程里最常见的一处系统性错误：报告会很好看，但它们描述的是另一份版图。

<figure markdown>
  ![Fill 与 Decap：空白区填金属虚片与去耦电容](../../assets/figures/signoff/signoff-09-fill-decap.webp)
  <figcaption markdown="1">填充不是「把空白涂满」，而是同时满足两项工艺约束：金属密度与供电稳定性。</figcaption>
</figure>

- metal fill（金属虚片）不连任何网络，只为让各层金属密度落进 CMP 要求的窗口；密度不足会研磨不均、金属厚度漂移，电阻跟着变。
- Fill Cell / decap 落在空白区的单元位置上：decap 提供就近电荷储备，压住电源纹波与动态 IR drop。
- 插入时机在详细布线之后、导出 GDSII 之前；顺序颠倒（先提取后填充）会让报告描述的是另一份版图。
- 填充会改变寄生与密度，插完必须重跑 RCX → STA → DRC。


## 一张图记住顺序
<figure markdown>
  ![签核的先后顺序](../../assets/figures/fig-signoff-order.svg)
  <figcaption markdown="1">四个阶段串起来才叫签核：几何冻结 → 寄生提取 → 电学检查 → 物理检查 → 人工复核，中间由 ECO 闭环兜住红项。</figcaption>
</figure>

- 提取链：布线完成 → Fill / Decap（几何冻结）→ RCX / PEX（parasitic extraction，寄生提取）出 SPEF → 签核 STA（MCMM）→ SI → 功耗 → IR Drop → EM。
- 任一项红就进 ECO（buffer / strap / decap / 加宽），改完回到提取，重新出 SPEF 再跑一遍。
- 电学全绿才进物理侧：GDSII 流出 → XOR → 天线 → DRC → LVS → ERC / PERC → LEC → DFM / Yield。
- 最后一关是人工复核（Tapeout Checklist），过了才送厂。

顺序里有两处不能调换：Fill 必须在提取之前，LEC 必须在 DRC 与 LVS 之后（LEC 用的是网表，不是版图，但它要证明的是「最终这份网表」）。

## 下一步

电学侧要跑六项检查，任何一项红都进 ECO，见 [3.5.2 电学签核：Signoff Prep](02-electrical.md)。

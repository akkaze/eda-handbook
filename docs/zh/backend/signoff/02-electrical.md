---
title: "签核：电学侧 Signoff Prep"
description: "RCX 出 SPEF、MCMM 签核 STA、信号完整性、功耗、静态与动态 IR drop、电迁移六项电学检查，以及红项唯一出路 ECO 的代价与顺序。"
---

# 签核：电学侧 Signoff Prep

签核不接受「流程内对象」，只接受文件。四项输入缺一或版本不配套，报告都不可信——用 `tt` 的 `.lib` 去解释 `ss` 的 SPEF，得到的 slack 毫无意义。

- 版图：`write_gds` 或 `def2gds` 把 DEF（design exchange format，记录单元坐标与布线结果的几何数据库）里的单元坐标与布线结果展开成完整 GDS；
- 网表：布线后的门级网表（可以带延迟信息，但 LVS 只用拓扑与器件参数）；
- 寄生：RCX 输出的 SPEF（standard parasitic exchange format，寄生参数的标准文本格式）；
- 约束与库：SDC（时序约束文件）与对应 corner 的 `.lib`。

## 1 寄生提取 RCX / PEX

从版图几何算出每根网的 R 与 C，写成标准格式 SPEF。工具是 StarRC、Quantus、Calibre xACT、OpenRCX 一类，按 RC corner（RC 角：电阻与电容各自的工艺涨落组合）出多份——Cworst、Cbest、RCworst、RCbest、Typical——供 STA 逐角反标。提取是整条电学签核链条的第一环：它错了，后面每一项都错。原理与精度分层见 [3.6 寄生提取（PEX）](../17-pex.md)。

<figure markdown>
  ![寄生提取：从版图几何到 SPEF](../../assets/figures/signoff/signoff-13-rcx-chain.webp)
  <figcaption markdown="1">整条电学签核链条：版图 → 寄生参数 R、C → SPEF → STA → slack，右下角是五份 RC corner 与常用工具。</figcaption>
</figure>

**为什么签核 STA 与 PnR 内部的 STA 结果不同**，有三个原因，缺一不可：

1. **提取精度**：流程内常用估算公式（按面积/周长折算），签核用场求解器或更细的 RC 表；
2. **corner 覆盖**：签核要跑全部工艺角与温度电压组合，流程内往往只跑一两个；
3. **OCV（on-chip variation，片上偏差）设置**：signoff 的 derate（人为加在延迟上的悲观系数）、AOCV/POCV 表更保守，也可能更精细，两边数字不可直接比较。

因此「流程内 slack 为 +0.05 ns」并不代表签核也过，通常要留出余量。

## 2 签核 STA（MCMM）

签核 STA 与流程内 STA 的区别不在「用哪条命令」而在覆盖面：MCMM（multi-corner multi-mode）要求每个 corner 与每个模式都有一条自己的时序视图，且各视图的 setup/hold 同时干净。

| 检查 | 最坏 corner | 为什么 |
| --- | --- | --- |
| setup | 慢角 SS、低压、高温 | 单元与线都变慢，data path 变长，周期不变 |
| hold | 快角 FF、高压、低温 | 数据来得太快，抢在时钟沿之后仍在变化 |

判据分两类：时序看 WNS / TNS（worst negative slack 与 total negative slack，最差的一条与全部负 slack 之和，都为 0 才算干净），电气规则看 max transition、max capacitance、max fanout 三类 DRV 是否越限。片上偏差的 derate 怎么加、加多少，见 [3.7 OCV：片上变异](../18-ocv.md)。

## 3 信号完整性 SI

把带**耦合电容**的 SPEF 与翻转活动率一起喂进去，算两件事：耦合噪声引起的 delta delay（某一根邻线翻转，让这根线的延迟忽长忽短），以及 glitch（毛刺，可能被下游触发器误采）。判据不是「零」，而是串扰增量在预留的余量之内、且没有致命毛刺——所以时序预算里要提前留出 SI 的那一份。

## 4 功耗

工具是 PrimePower、Joules 一类，输入是网表加 VCD/SAIF（记录信号翻转的波形与活动率文件），输出三项分开报：internal（短路与充放电）、switching（连线电容翻转）、leakage（静态漏电）。三项分别对预算，任何一项超了，封装与散热选型就不成立。

## 5 静态与动态 IR Drop

金属网格有电阻，电流流过就掉压。单元拿到的 $V_{DD}$ 比标称低，延迟变大，严重时触发器直接失效。判定看「最差节点掉了多少百分比」：

| 类型 | 激励 | 常见判据 |
| --- | --- | --- |
| 静态 IR drop | 平均电流 | 压降 $< 5\%\,V_{DD}$ |
| 动态 IR drop | 最坏开关窗口的瞬态波形 | 瞬时压降 $< 10\%\,V_{DD}$ |

## 6 电迁移 EM

**EM（电迁移）** 与 IR drop 常被合称「功耗完整性」，但失效机理完全不同：电流密度过大时，金属原子被电子流推着迁移，长期运行后形成空洞或小丘，最终断路或短路。两者共用一条电流密度的判断式：

$$J=\frac{I}{W\cdot T}\le J_{\max}(T,\text{duty})$$

$W$ 是线宽、$T$ 是金属厚度，$J_{\max}$ 随温度与电流占空比下降。所以电源网格的宽度不是「越粗越安全就不用算」——温度一升，允许的电流密度就变小，签核必须在最坏温度下检查。判据是十年寿命限值：金属线、过孔分别对各自的限值。

## ECO：红项的唯一出路

任何一项红，都不是「记一笔继续走」，而是回到设计里改（ECO，engineering change order，工程变更单）：插 buffer、加电源 strap（横跨网格的宽电源条）、加 decap、加宽金属（metal widening），改完重新提取寄生、重跑 STA 与功耗/IR/EM，直到全绿。

<figure markdown>
  ![插缓冲器隔离负载](../../assets/figures/signoff/signoff-02-buffer-eco.webp)
  <figcaption markdown="1">ECO 里最常用的动作是插 buffer：前级只需驱动一个输入，把大负载挡在 buffer 后面，边沿变陡、到达时间提前。</figcaption>
</figure>

- 代价是面积、功耗，以及一个新的缓冲器本身也要被算进时钟与数据路径的延迟里。

!!! warning "ECO 之后必须重跑提取"
    ECO 改了金属，几何就变了，之前那份 SPEF 已经过期。直接改完就报「修好了」，等于用旧地图找新路——必须重新提取、重跑 STA，全绿之后才能导出。

<figure markdown>
  ![功耗与 IR Drop 会反打时序](../../assets/figures/signoff/signoff-06-ir-drop.webp)
  <figcaption markdown="1">IR Drop 与电压降会反过来打时序：电压低 → 单元变慢 → setup 违例 → 修时序又增加翻转与功耗。</figcaption>
</figure>

- 静态压降由平均电流决定，反映供电网络本身的电阻；动态压降由瞬时大电流决定，出现在时钟跳变、模块同时翻转时。
- 分析要盯三处：power grid 的电阻与通孔数量、封装与板级供电的压降、温度与漏电的相互影响。
- 所以 IR Drop 与时序互为因果，必须一起收敛，不能先修完一个再修另一个。

<figure markdown>
  ![ECO 循环：定位违例、改网表或布线、重新提取](../../assets/figures/signoff/signoff-12-eco-loop.webp)
  <figcaption markdown="1">一轮 ECO 就是一个闭环：定位违例 → 改网表或布线 → 重新提取 RC → 重跑 STA，仍红则再循环。</figcaption>
</figure>

- 什么时候用：时序违例（换驱动、插 buffer、调尺寸）、DRC 与天线红项（局部改线、跳线）、LVS 不一致（补连接、删多余器件）。
- 两类改法：功能型 ECO 改逻辑，必须过 LEC 等价检查；物理型 ECO 只动布局布线，逻辑不变。
- 代价：越晚返工越贵，一轮 ECO 意味着重新提取、重跑全套签核。
- 原则：改动只落在预期区域，改完用 XOR 确认没有波及别处。

## 下一步

电学全绿之后才轮到几何本身，见 [3.5.3 物理签核：Physical Signoff](03-physical.md)。

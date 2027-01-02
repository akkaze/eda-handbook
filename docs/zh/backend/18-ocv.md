---
title: OCV：片上变异
description: 同一颗 die、同一个 PVT 角下，晶体管与连线仍然有延迟散布：OCV 用一对 derate 给 setup/hold 记账，CPPR 把重复悲观的那一份返还，AOCV 与 POCV 则是同一件事的精细化版本。
---

# OCV：片上变异

OCV（on-chip variation，片上变异）指同一颗 die 内部、同一个 PVT 角（process、voltage、temperature 三个条件的一组取值）下，不同位置的晶体管与连线因为局部工艺、电压、温度差异而表现出的延迟散布。

它在 STA 里扮演的角色很特别：**不是物理步骤，而是一套保守记账机制**。工具不会因此给出更准的模型，只会给你一个更悲观的乘数——先把最坏情况算进去，再看设计还剩多少余量。

## 为什么需要 OCV

PVT 角（SS / FF / TT）解决的是 die 与 die、批次与批次之间的整体偏移：整片一起慢，或整片一起快。角选对了，仍然有一层偏差没被覆盖：

| 偏差来源 | 空间尺度 | 造成的后果 |
| --- | --- | --- |
| 光刻局部误差（CD 偏差，CD 即 critical dimension，线宽这类特征尺寸） | 相邻几个单元 | 同型号单元的延迟不再相同 |
| 随机掺杂涨落（Vt 失配，Vt 即阈值电压） | 单管 | 阈值电压与驱动能力有差异 |
| IR 压降（IR drop）梯度 | 数百微米 | 离电源 pad 远的一端拿到更低的 $V_{DD}$，更慢 |
| 模块间温差 | 模块级 | 热点区域的延迟偏离标称值 |

如果不引入 OCV，STA 就等于假设 launch（发射端，把数据打出去的那个触发器）与 capture（捕获端，采样数据的那个触发器）「同步地快、同步地慢」。这是一场赌博：赌整颗芯片在片内完全均匀。OCV 做的事情是把这笔赌注换成一对乘数，让最坏组合（launch 一路最慢、capture 一路最快）显式地进入算术。

<figure markdown>
  ![四类片内偏差：CD 偏差、Vt 失配、IR 压降、模块温差](../assets/figures/sta/sta-05-why-ocv.webp)
  <figcaption markdown="1">PVT 角只解决 die 与 die、批次与批次之间的整片偏移；角选对了，片内仍有一层偏差没被覆盖。</figcaption>
</figure>

- 光刻局部误差（CD 偏差）出现在相邻几个单元，让同型号单元的延迟不再相同。
- 随机掺杂涨落（Vt 失配）出现在单管，阈值电压与驱动能力出现差异。
- IR 压降梯度跨数百微米，离电源 pad 远的一端拿到更低的 $V_{DD}$、更慢；模块间温差则让热点区域的延迟偏离标称值。
- 不引入 OCV，STA 就等于假设 launch 与 capture 同步地快、同步地慢。

## 施加方向：setup 与 hold 恰好相反

同一个 derate（缩放系数，乘在延迟上表示比标称慢或快多少），对 setup 和 hold 的悲观方向是反的：

```text
setup 检查（让数据尽量晚、时钟尽量早）      hold 检查（让数据尽量早、时钟尽量晚）
launch clock  × late  derate（变慢）        launch clock  × early derate（变快）
data path     × late  derate（变慢）        data path     × early derate（变快）
capture clock × early derate（变快）        capture clock × late  derate（变慢）
```

原因还是那条：setup 怕「数据来太晚」，hold 怕「数据变得太快」。所以工具读同一份 derate 配置，在两种检查里选择相反的极端。

<figure markdown>
  ![setup 与 hold 取 derate 的方向恰好相反](../assets/figures/sta/sta-06-derate-direction.webp)
  <figcaption markdown="1">工具读同一份 derate 配置，在两种检查里选择相反的极端。</figcaption>
</figure>

- setup：launch clock 与 data path 取 late（变慢），capture clock 取 early（变快），让数据尽量晚、时钟尽量早。
- hold：launch clock 与 data path 取 early（变快），capture clock 取 late（变慢），方向刚好相反。
- 一句话：setup 怕数据来太晚，hold 怕数据变太快。

## 公式

$$t_{\text{derated}} = t_{\text{nominal}} \times (1 + \text{derate}_{\text{late}})
\qquad\text{或}\qquad
t_{\text{derated}} = t_{\text{nominal}} \times (1 - \text{derate}_{\text{early}})$$

典型 derate 在 3%~10% 之间；工艺越先进，这个数越大——线宽越小，局部偏差在总延迟里占的比例越高。

## PrimeTime 写法

```tcl
# 对单元延迟与线延迟同时施加：晚方向 ×1.1，早方向 ×0.9
set_timing_derate -early 0.9 -late 1.1 -cell_delay -net_delay
```

`-early` 与 `-late` 分别对应「取快」与「取慢」两个视图；`-cell_delay` / `-net_delay` 说明单元延迟与线延迟都要乘。想分对象设置就不写这两个开关，改成分别对单元、对网络、甚至对某个时钟域下命令。

<figure markdown>
  ![derate 乘在四个成分上，以及 PrimeTime 的写法](../assets/figures/sta/sta-07-derate-formula.webp)
  <figcaption markdown="1">derate 分别乘在 launch、data、capture、setup 四项上，一条命令同时定义取快与取慢两个视图。</figcaption>
</figure>

- 公式：$\text{Slack}=(T+\text{capture}-\text{launch})-\text{data}-\text{setup}$。
- `set_timing_derate -early 0.9 -late 1.1 -cell_delay -net_delay`：`-early` 与 `-late` 分别对应取快、取慢两个视图。
- `-cell_delay` / `-net_delay` 表示单元延迟与线延迟都要乘；想分对象设置，就分别对单元、网络或某个时钟域下命令。

## 数值例子

一条 setup 路径，四个成分：launch 时钟到达 2.0 ns、数据路径 5.2 ns、capture 时钟到达 2.06 ns、setup 要求 0.35 ns。不加 derate 时能跑的最小周期是：

$$T_{\min} = 2.0 + 5.2 - 2.06 + 0.35 = 5.49\ \text{ns}$$

加上 `-early 0.9 -late 1.1` 之后：

| 成分 | 名义值 (ns) | 施加的 derate | 乘后 (ns) |
| --- | --- | --- | --- |
| launch clock | 2.0 | $\times 1.1$（late） | 2.2 |
| data path | 5.2 | $\times 1.1$（late） | 5.72 |
| capture clock | 2.06 | $\times 0.9$（early） | 1.854 |
| setup 要求 | 0.35 | $\times 1.1$（late） | 0.385 |
| 合计 | 5.49 | — | 6.451 |

也就是说，一对 10% 的 derate 把周期从 5.49 ns 推到了 6.451 ns，约 +17.5%。换成频率，就是「能跑 182 MHz」变成「只能跑 155 MHz」——这就是 OCV 在项目里的真实分量。

!!! warning "原文这处系数对不上，别照抄"
    原始材料把这一例写成 $2.4 + 6.24 - 1.854 + 0.385 = 7.171\ \text{ns}$，并说周期被推高约 31%。这个 7.171 ns 是按 **×1.2** 算出来的：$2.0\times1.2=2.4$、$5.2\times1.2=6.24$。它与前面给出的 `-early 0.9 / -late 1.1` 不一致——按 1.1 算，launch 应是 2.2 而不是 2.4。也就是说原文在同一例里混用了两个系数，并把 31% 与 1.1 的写法摆在一起。

    本页保留 7.171 ns 与 31% 这两个数字，但请把它们理解为「按 ×1.2 计算」的结果；严格按 `-late 1.1` 计算是 6.451 ns（+17.5%）。真实项目一律以 `set_timing_derate` 的实际取值与签核报告为准，不要照抄任何示例里的 1.1、1.2 或 10%。

<figure markdown>
  ![一对 10% derate 让路径从 5.49 ns 变成 6.451 ns](../assets/figures/sta/sta-08-derate-example.webp)
  <figcaption markdown="1">一对 10% 的 derate 会让一条 5.49 ns 的路径变成 6.451 ns，频率从 182 MHz 掉到 155 MHz。</figcaption>
</figure>

- 四个成分：launch clock 2.0 ns、data path 5.2 ns、capture clock 2.06 ns、setup 要求 0.35 ns，乘完 derate 合计约 6.451 ns。
- 相对变化约 +17.5%，不是 +10%——四项里三项被放大、一项被缩小，悲观度会叠加。
- 上面按 `-late 1.1` 计算；示例系数随工艺与签核报告变化，不要当常数。

## CPPR / CRPR：把重复悲观返还一部分

launch 与 capture 的时钟通常共享一段树（从同一个根出来，走过同一串 buffer）。这段公共路径不可能同时「最快」和「最慢」，但用 derate 分别乘的时候，工具会在 late 视图里把它算慢一次、在 early 视图里又算快一次——多扣了一份本不该扣的时间。

CPPR（common path pessimism removal，Cadence 叫这个名字，Synopsys 叫 CRPR）就是把这份重复悲观还回来：

$$\text{credit} = \text{arrival}(\text{common}, \text{late}) - \text{arrival}(\text{common}, \text{early})$$

修正后的 slack 等于原始 slack 加回 credit。返还款的大小等于公共路径在两种 derate 下的达到时间差，路径共享得越多、树越深，返还越多。

!!! warning "报告没开 CPPR，slack 会假红"
    同一个设计，开与不开 CPPR 的 slack 常常差几十 ps，足以让一条本来干净的路径显示为违例。看签核报告时先确认这一点：`report_checks` 里有没有 `crpr` 相关的提示、工具是否默认开启。据此去「修」一条并不存在的违例，是新手最常见的白工。

<figure markdown>
  ![CPPR：公共路径被算两次，要把 credit 还回来](../assets/figures/sta/sta-09-cppr-credit.webp)
  <figcaption markdown="1">launch 与 capture 共享的那段时钟树不可能同时最快又最慢，分别乘 derate 等于多扣了一份。</figcaption>
</figure>

- 时钟从源点到分叉点走的是同一段线，late 视图与 early 视图各算一次，就重复悲观了一次。
- 修正：$\text{slack}_{\text{修正}}=\text{slack}_{\text{原始}}+\text{credit}$，credit 等于公共路径在两种 derate 下的到达时间差。
- 路径共享越多、树越深，返还越多；报告没开 CPPR，slack 会假紧。

## 三代演进：OCV → AOCV → POCV

给全芯片乘同一个 derate 太粗：一条十级的路径和一条两级的路径被同等对待，而级数越多，偏差按统计规律越会互相抵消。于是有了两代精细化模型。

| 模型 | 依据 | 悲观度 | 适用工艺 | 一句话直觉 |
| --- | --- | --- | --- | --- |
| OCV | 全局固定 derate（如 ±10%） | 最高，一刀切 | 90 nm 及以上 | 全员恶人 |
| AOCV | 按逻辑深度与物理距离查表，深度越大、距离越远，derate 越小 | 中等 | 65~16 nm | 分级管理 |
| POCV / SOCV（parametric / statistical OCV） | 每个单元的延迟建模为 $\mu + n\sigma$，常取 $3\sigma$；$\sigma$ 由 LVF（Liberty variation format，把每个单元的 $\sigma$ 写进库的扩展格式）库提供 | 最低，且带统计意义 | 16 nm 及以下签核默认 | 精准画像 |

AOCV 的表格是二维的：一维是级数（depth），一维是物理距离（distance），查到的 derate 随两者增大而减小——因为越长的路径，各段偏差互相抵消的机会越多。POCV 更进一步，把每条弧当随机变量，路径上按方差相加：

$$\sigma_{\text{path}} = \sqrt{\sum_i \sigma_i^2},\qquad
t_{\text{path}} = \sum_i \mu_i + n\sqrt{\sum_i \sigma_i^2}$$

注意这里不是把 $\sigma$ 直接相加，而是「平方和开根号」：独立的随机偏差部分抵消，所以路径越长，相对悲观度越低。这也解释了为什么先进工艺反而敢用看起来「更松」的模型——它不是放松，而是把悲观放到了该放的地方。

<figure markdown>
  ![三代演进：OCV、AOCV、POCV 的悲观度与依据](../assets/figures/sta/sta-03-ocv-generations.webp)
  <figcaption markdown="1">给全芯片乘同一个 derate 太粗：一条十级的路径和一条两级的路径被同等对待，而级数越多，偏差按统计规律越会互相抵消。</figcaption>
</figure>

- OCV：全局固定 derate（如 ±10%），悲观度最高、一刀切，适用 90 nm 及以上。
- AOCV：按逻辑深度与物理距离查表，深度越大、距离越远 derate 越小，悲观度中等，65–16 nm 常用。
- POCV / SOCV：每个单元的延迟建模为 $\mu\pm n\sigma$（常取 $n=3$，$\sigma$ 来自 LVF 库），悲观度最低但带统计意义，16 nm 及以下签核默认。
- 一句话直觉：全员恶人 → 分级管理 → 精准画像。

## 与相邻概念的分界

| 概念 | 它做什么 | 与 OCV 的关系 |
| --- | --- | --- |
| PVT corner（SS / FF / TT） | 把整颗 die 的延迟整体挪动 | 角间偏移与片内散布是两回事，**两者同时施加**：OCV 是同一个 corner 内部的相对偏差 |
| uncertainty（`set_clock_uncertainty`） | 手工给一个死数，含 jitter（时钟沿位置的随机抖动）与安全边际 | OCV 由 derate 或统计模型自动算出，uncertainty 是人填的；两者会叠加，若 uncertainty 里已经预留了 OCV 的份量就是双重悲观 |
| 签核 STA | 在全部 corner、全部 mode 下跑时序 | OCV ⊂ 签核 STA：普通 STA 常用单角 + 小 derate，签核 STA 必须 MCMM（multi-corner multi-mode，多工艺角配多工作模式一起分析）× OCV/AOCV/POCV 全跑 |

一句话总结：**OCV 不让你更接近真实，只让你更不容易乐观**。它把「片内不均匀」折成一个乘数，AOCV 与 POCV 只是把这个乘数做得更贴身，CPPR 则把其中重复的那一份还给你。

## 下一步

derate 最终要落回那条 slack 算式里，看它在 launch、data、capture、setup 四项中分别乘在哪一项上，见 [3.3 时钟树综合与时序分析](cts-sta/01-clock.md)；这些 derate 在签核流程里怎么与多 corner、多模式一起组织成报告，见 [3.5 签核与交付](signoff/01-two-stages.md)。

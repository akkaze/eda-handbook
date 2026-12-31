---
title: 时钟树综合与时序分析
description: 时钟从理想网络变成真实走线后产生的 latency 与 skew，CTS 在优化什么，以及 arrival、required、slack 三个数字如何决定 setup 与 hold 是否成立。
---

# 时钟树综合与时序分析

时钟是整块芯片里唯一必须「几乎同时」到达所有地方的信号。综合刚结束时，工具假装它做到了：零延迟、零偏差。真实硅片上时钟也要走金属、过缓冲器，于是有了延迟与延迟差。

这一节先讲时钟树综合（CTS，clock tree synthesis）要把哪些数字压下去，再用同一套数字讲清楚时序分析（STA，static timing analysis）在算什么。

## 从理想时钟到真实时钟

布局之后，`clk` 端口到每个触发器 `CK` 引脚之间还只是逻辑连接。CTS 要做的事，就是把它变成一棵真实的树：

<figure markdown>
  ![时钟树结构](../assets/figures/fig-clock-tree.svg)
  <figcaption markdown="1">树根是时钟端口，三级 buffer 展开成分支，叶子是每个触发器的 CK 引脚。右侧两个定义要分清：skew 是叶子之间到达时间的差，latency（insertion delay）是根到叶的绝对延迟。</figcaption>
</figure>

$$\mathrm{skew}=\max_{i}\,t_{\text{leaf},i}-\min_{i}\,t_{\text{leaf},i},\qquad
\mathrm{latency}=\overline{t_{\text{leaf}}}-t_{\text{root}}$$

- **latency（插入延迟）**：时钟从端口走到叶子的绝对时间。它不影响触发器之间能不能对上，但影响芯片与外部世界接口的时序。
- **skew（偏差）**：叶子之间到达时间的差。它直接影响 setup 与 hold——早到的时钟沿会吃掉数据路径的时间。

CTS 之前 STA 用理想时钟（ideal clock）模型，此后切换到传播时钟（propagated clock）：工具真的沿着这棵树累加延迟。这个模式切换是后端里最容易被忽略的一处，很多「CTS 后时序突然变差」的报告只是从理想假设切换到了真实网络。

## CTS 在优化什么

CTS 的目标可以写成一串带约束的最优化：把 skew 压进目标（通常要求远小于时钟周期的 5%），同时让 latency 可控、功耗与面积不失控。手段有五种：

1. **平衡树结构**：H-tree 或平衡缓冲树，让根到每个叶子的级数与线长接近，从而延迟接近；
2. **缓冲器尺寸选择**：分支扇出大的地方用强驱动 buffer，叶子附近用弱 buffer，减少过冲与功耗；
3. **NDR（non-default rule）**：时钟线用更宽的线、双倍间距，降低电阻与串扰，代价是占用更多布线资源；
4. **时钟门控检查**：`clock gating` 单元必须放在树上的正确位置，且不能引入额外 skew；
5. **叶子负载均衡**：把扇出过大的节点拆开，避免某一条支路被拖慢。

| 指标 | 含义 | 典型要求 |
| --- | --- | --- |
| skew | 叶间最大到达差 | 远小于周期，常见目标为周期的 3%~5% |
| insertion delay | 根到叶的平均延迟 | 越小越好，且各分支接近 |
| transition | 时钟沿的上升/下降时间 | 不超过库给出的 max_transition |
| clock buffer 数 | 树上插入的缓冲器实例数 | 受面积与功耗预算约束 |
| clock power | 时钟网络动态功耗 | 常占全芯片动态功耗的 20%~40% |

时钟树是整块芯片翻转最频繁的网络，它的功耗占比天然偏高，所以 CTS 从来不是「把 skew 压到零」的单目标问题。

## STA：把电路看成有向图

时序分析的模型极其简单：把每个单元与每段连线看成有向边，边上带延迟；沿路径从起点累加就是到达时间（arrival）。每个终点还有一个允许的最晚时间（required），两者相减就是 slack。

<figure markdown>
  ![一条时序路径](../assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">launch 时钟把数据从 FF1 打出去，经过组合逻辑，在下一个时钟沿被 FF2 采样。路径上四项延迟都要算进去：Tclk2q、Tlogic、两端时钟的到达差 Tskew，以及 FF2 的 setup 要求。</figcaption>
</figure>

$$\mathrm{slack}=\mathrm{required}-\mathrm{arrival},\qquad
\mathrm{required}=T_{\text{period}}+T_{\text{skew}}-T_{\text{setup}}$$

slack 为负就是违例。整条路径上 slack 最小的那条叫关键路径（critical path），所有优化工具都盯着它。`report_checks` 打印的就是某条路径的 arrival、required 与 slack 三元组，外加每一级的增量延迟。

把时钟模式与这两个方向放在一张图里：

<figure markdown>
  ![两种时钟模式与 arrival / required 两个方向](../assets/figures/fig-sta-directions.svg)
  <figcaption markdown="1">上：Ideal 与 Propagated 两种时钟模式；下：arrival 前向、required 后向；底部 slack 恒为两者之差。</figcaption>
</figure>

- **Ideal（理想，默认）**：布局布线之前用，把时钟网络的延迟直接弃掉、skew 记 0，只用来做预算；
- **Propagated（传播）**：布局布线之后用，把时钟从源到发射与捕获触发器引脚的真实延迟都算进去，于是 $\text{clock skew}=t_{\text{capture}}-t_{\text{launch}}$ 从假设变成实测量；
- **arrival（前向传播）**：每级用前一级的 transition 查本征延迟，形成「转换时间 → 延迟 → 新转换时间」的级联，一路加到捕获端；
- **required（后向传播）**：从输出端口或数据引脚出发，按建立或保持约束逐段往回扣减，扣到同一个发射时钟沿；
- **slack**：$\text{slack}=\text{required}-\text{arrival}$，两者都相对发射时钟沿记录。

<figure markdown>
  ![静态时序分析的四个步骤](../assets/figures/sta/sta-01-four-steps.webp)
  <figcaption markdown="1">STA 不跑仿真：读门级网表、时序库与 SDC，把所有路径按时序图遍历一遍，逐条检查建立与保持。</figcaption>
</figure>

- 输入与建模：网表给连接，`.lib` 给每条弧的延迟，SDC 给时钟与输入输出延迟。
- 时序图与路径：顶点是引脚、边是弧，按起点（输入端口或触发器）与终点分类，取最慢与最快两种情形。
- 建立与保持：$T_{\text{setup}}$ 要求数据在时钟沿前稳定，$T_{\text{hold}}$ 要求沿后继续保持，slack 为负即违例。
- 报告与收敛：先修最差的一条，改完重跑，直到 slack 全为正——它只回答时序收不收敛，不判断功能对不对。

## setup 与 hold：两条方向相反的生死线

setup 与 hold 是同一个触发器对数据的两个要求，方向相反：

<figure markdown>
  ![setup 与 hold 窗口](../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">阴影区是数据必须保持稳定的窗口：时钟沿之前一段是 Tsetup，之后一段是 Thold。数据落在窗口内就是违例；底部红字分别说明「来太晚」与「变太快」两类失败。</figcaption>
</figure>

- **setup**：数据必须比时钟沿早 Tsetup 稳定。违例意味着数据来太晚，路径太长或周期太短。
- **hold**：时钟沿之后数据还得稳住 Thold。违例意味着数据变得太快——这条路径太短，且与时钟周期无关。

两者的 corner 依赖正好相反，这也是 STA 必须跑多 corner 的根本原因：

| 检查 | 最坏 corner | 为什么 |
| --- | --- | --- |
| setup | 慢角 `ss`（低压高温） | 单元与线都变慢，arrival 变大，required 不变 |
| hold | 快角 `ff`（高压低温） | 数据路径变快，越容易抢在时钟沿之后还继续变化 |

!!! warning "hold 违例不能靠降频修"
    setup 违例可以降频（周期变长，required 变大）。但 hold 的 required 里没有周期项，降频完全无效，只能往短路径里加延迟或调整时钟树。所以「先修 setup 再看 hold」的顺序是错的，很多流程会先保证 hold 干净。

## OCV、CPPR 与 AOCV/POCV

真实芯片上同一批单元也会有快有慢，这叫片上偏差（OCV，on-chip variation）。工具的处理方式是在最坏路径的延迟上乘一个 derate 系数（例如 1.05），给悲观留余量。

但这样做会重复悲观：如果 launch 与 capture 的时钟共享同一段树，那么这段公共路径不可能同时「最慢」和「最快」。CPPR（common path pessimism removal）就是把这段公共路径上的晚-早差补回来：

$$\text{credit}=(\text{late}-\text{early})\big|_{\text{common path}}$$

AOCV 与 POCV 是两种更细的模型：前者按级数与物理距离给出随路径长度变化的 derate，后者把延迟当成随机变量做统计求和（均值 + 方差）。名字不同，目的都是「少一点保守」——保守过头会让设计为了不存在的违例反复返工。

推导细节、CRPR 的返还公式与三代的适用范围，见 [3.7 OCV：片上变异](18-ocv.md)。

<figure markdown>
  ![时序签核：所有 corner 都要正 slack](../assets/figures/sta/sta-04-corner-pairs.webp)
  <figcaption markdown="1">时序签核看的是所有 corner 下的最差组合，而不是典型情况。</figcaption>
</figure>

- setup 怕太慢（慢工艺、低电压、高温），hold 怕太快（快工艺、高电压、低温），两者要在同一套寄生下同时成立。
- slack 为负即违例，单位 ns 或 ps；$\text{setup slack}=(T+t_{\text{capture}}-t_{\text{launch}})-t_{\text{data}}-t_{\text{setup}}$。
- 三个易漏点：OCV/AOCV/POCV 的建模、CPPR 返还的 credit、CRPR 与 SI 串扰。

## DRV：先看这三条

设计规则违例（DRV，design rule violation）不是功能错误，但会破坏时序模型的假设：

| DRV | 含义 | 常见成因 |
| --- | --- | --- |
| max_transition | 信号边沿不能太缓 | 驱动太弱、扇出太大 |
| max_capacitance | 单条输出驱动的总电容不能超限 | 一根网挂了太多输入 |
| max_fanout | 单个输出的扇出数上限 | 复位/使能信号扇出过宽 |

DRV 通常在时序报告里附带出现（`-fields` 打印出 slew 与 cap），`report_check_types -violators` 能一次性列出所有越限项。修 DRV 往往顺手就修好了时序：插 buffer、拆负载、换强驱动，三件事同时改善边沿与延迟。

## 在 OpenSTA / OpenROAD 里读报告
```tcl
# 读两个 corner 的库；setup 看 ss，hold 看 ff，缺一个都判不了
read_liberty $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__ff_n40C_1v95.lib

# 读网表并链接成层次结构；失败通常是库缺单元
read_verilog netlist/and_or.v
link_design and_or

# 读约束：时钟周期、输入输出延迟、例外路径都在这里
read_sdc constraints/and_or.sdc

# 同时报 setup 与 hold 最差路径，附带 slew/cap/输入引脚，保留 3 位
report_checks -path_delay min_max -fields {slew cap input_pins} -digits 3

# 汇总：总负 slack 与最差负 slack；两个都为 0 才算干净
report_tns
report_wns

# 只列越限项（transition/cap/fanout）；没有输出即没有 DRV
report_check_types -violators

```

本例只有 5 个单元、1 个触发器，路径数极少，`report_checks` 一屏就能看完。真实设计里它只会打印最差的若干条，要配合 `-group_count` 或按 group 分别报。

!!! tip "先确认时钟模式"
    报告里的数字对不上时，第一件事是确认时钟是 ideal 还是 propagated、周期是否真的是 SDC 里写的那个。时钟模式弄错，后面所有 slack 都不可信。

## 修违例的手段

| 手段 | 作用 | 代价 |
| --- | --- | --- |
| 降频（拉长周期） | 增大 required，直接消除 setup 违例 | 性能下降，等于改需求 |
| 加流水线（pipeline） | 把长组合路径切成两段 | 增加寄存器与延迟周期 |
| resize / 换 LVT 单元 | 减小时延，边沿更陡 | 面积与漏电上升 |
| 插 buffer | 打断长线、增强驱动 | 面积与功耗上升，可能引入新的 skew |
| 缩短物理距离 | 布局上把相关单元拉近 | 受 floorplan 约束 |
| 减少 fanout | 拆分高扇出网 | 增加单元数 |

修违例的本质是在「性能、面积、功耗」之间换筹码，没有免费的选项。

## 缓冲器：驱动能力与修违例

上面表格里「插 buffer」出现得最频繁，但它改变的不是路径有多长，而是前级看到多少电容、边沿有多陡。

<figure markdown>
  ![驱动能力：把边沿变陡](../assets/figures/clock/clock-fix-01-drive-strength.webp)
  <figcaption markdown="1">负载电容固定时，驱动电流越大、充放电越快：弱驱动的输出转换时间 $t_r$ 长，强驱动短。下半部分用三级反相器说明分级放大——前级小、后级大，输出电流逐级增强，把边沿变陡，后级的输入转换时间与延迟一起下降。</figcaption>
</figure>

<figure markdown>
  ![缓冲器能解决与不能解决的时序问题](../assets/figures/clock/clock-fix-02-what-buffers-fix.webp)
  <figcaption markdown="1">左栏是插 buffer 能解决的四类：扇出过大（前级只驱动一个输入）、负载被隔离、长线转换太慢（分级放大让边沿变陡）、时钟偏斜过大（对称网络使各分支到达时间接近）。右栏是它解决不了的：逻辑级数太多、异步跨域、hold 违例（信号来得太快，需要的是加延迟而不是加驱动），以及面积与功耗预算——每个缓冲器都要占面积、吃功耗。</figcaption>
</figure>

图底的判断标准值得记：先看违例来自负载与偏斜，还是来自逻辑结构与跨域。前者插 buffer 有效，后者只能改结构。

## 时钟门控：省电与代价

时钟是整块芯片翻转最频繁的网络，前面说它常占动态功耗的 20%~40%。门控（clock gating）就是把这部分翻转按需关掉：用一个使能信号决定时钟要不要送到下游。

<figure markdown>
  ![时钟门控原理](../assets/figures/clock/clock-gating-01-principle.webp)
  <figcaption markdown="1">左边是没有门控的触发器：时钟一直在翻转，即使数据不变；右边在时钟路径上加一个受 EN 控制的与门，EN 为低时时钟停摆，触发器不再翻转。底部一句点明本质——用使能信号控制时钟是否送到下游，被关掉的分支不再产生动态翻转功耗。</figcaption>
</figure>

<figure markdown>
  ![省电来自哪里](../assets/figures/clock/clock-gating-02-power.webp)
  <figcaption markdown="1">动态功耗 $P=\alpha C V^2 f$ 里的 $\alpha$ 是翻转活动率：无门控时时钟树与触发器每次翻转，$\alpha\approx 1$；门控后被关断的分支 $\alpha\to 0$。下方三段说明作用范围——时钟树网络与触发器时钟端可以被直接消除，数据通路不受影响；末行强调省电量取决于被关断部分的电容与关断时间比例，不按门控单元个数计算。</figcaption>
</figure>

<figure markdown>
  ![门控对时序的影响](../assets/figures/clock/clock-gating-03-timing-impact.webp)
  <figcaption markdown="1">门控单元本身就是时钟路径上的一个延迟源：门控后新增 $t_{\text{gote}}$，但各分支由同一个门控点分出、同源分叉，偏斜反而更小。下面的表把影响分开列：setup 余量仍然充足，hold 需要重新核算，skew 减小。</figcaption>
</figure>

!!! warning "使能信号的时序风险"
    门控单元把 EN 直接接进时钟路径，EN 若在时钟有效沿附近变化，输出可能被削出半个脉冲，下游触发器就会采到宽度不足的时钟。所以集成时钟门控单元（ICG）内部用「时钟低电平期间采样」的锁存器锁住 EN：使能信号必须像数据一样满足建立/保持要求，CTS 阶段还要确认门控单元被放在树上的正确位置，不引入额外 skew。

## 时钟树：缓冲、扇出与偏斜

CTS 干的事说白了是「用缓冲器把一棵树搭出来」，所以先把缓冲器本身看清楚。

<figure markdown>
  ![缓冲器：放大驱动能力的电路](../assets/figures/clock/clock-tree-01-buffer-basics.webp)
  <figcaption markdown="1">缓冲器是「一个输入、多个同相输出」的电路：输出与输入同相，驱动电流被放大。右上对比「1 驱动 1」与「1 驱动 4」——扇出越大，需要的驱动能力越强；中部分层插入缓冲器，把高扇出网络拆成多级、逐级增大驱动；底部时间轴对比短路径与长路径的到达差，那段差就是 skew。</figcaption>
</figure>

<figure markdown>
  ![多级分叉：从一条长链到一棵树](../assets/figures/clock/clock-tree-02-fanout-tree.webp)
  <figcaption markdown="1">一条要驱动大量负载的长链，会被改写成一根分层的树：根缓冲器只驱动下一层的少数几个缓冲器，它们再各自驱动更下一层，负载被逐级拆小，每一级的上升沿仍然陡。这也是「时钟树」这个名字的来历——不是一条线，而是一棵树。</figcaption>
</figure>

<figure markdown>
  ![偏斜：让所有触发器尽量同时收到时钟](../assets/figures/clock/clock-tree-03-skew.webp)
  <figcaption markdown="1">插入前，各分支走各自 fabric 线，路径长短不齐，到达时间散开；插入 BUFG 后各分支从同一个缓冲器出发、路径对称，到达时间靠拢。中间的时间轴把两种情形画在一起对比，公式是 $\text{skew}=t_{\text{capture}}-t_{\text{launch}}$，底注说明偏斜越小，时序预算里能留给数据的裕量越多。</figcaption>
</figure>

<figure markdown>
  ![STA 里的时钟偏斜：propagated 模式](../assets/figures/clock/clock-tree-04-propagated-skew.webp)
  <figcaption markdown="1">做完 CTS 后 STA 必须切到 propagated 模式，下方对照两种模式。

  - 时钟沿不再按理想波形假设，而是从时钟源沿实际缓冲器与线延迟算到每个触发器的时钟引脚，$\text{skew}=t_{\text{clk,capture}}-t_{\text{clk,launch}}$ 由真实的到达时间相减得到。
  - 下面的对照表列出 ideal 与 propagated 两种模式的差别——前者假设时钟瞬时到达、只算逻辑延迟，后者把时钟网络自己的延迟也算进 setup/hold。
  </figcaption>
</figure>

## slack：余量、两种检查与最高频率

<figure markdown>
  ![slack 的定义](../assets/figures/sta/slack-01-definition.webp)
  <figcaption markdown="1">slack 被写成两个时间的差：数据实际到达的时间（arrival）与它被要求到达的时间（required）。图里把两边的构成逐项拆开，底部的 $\text{slack}=\text{required}-\text{arrival}$ 是后面所有讨论的起点——正值为余量，负值为违例。</figcaption>
</figure>

<figure markdown>
  ![两种检查，两种 slack](../assets/figures/sta/slack-02-setup-hold.webp)
  <figcaption markdown="1">setup 与 hold 两种检查各用一条公式，方向正好相反。

  - setup 用最慢路径算 $\text{slack}_{\text{setup}}=\text{required}_{\text{setup}}-\text{arrival}_{\max}$：为负说明信号来不及在捕获沿之前稳定。
  - hold 用最快路径算 $\text{slack}_{\text{hold}}=\text{arrival}_{\min}-\text{required}_{\text{hold}}$：为负说明新值来得太快、旧值尚未锁稳。
  - 两个公式的方向正好相反，所以时序模型必须同时提供 max_delay 与 min_delay。
  </figcaption>
</figure>

<figure markdown>
  ![slack 正负的含义](../assets/figures/sta/slack-03-positive-negative.webp)
  <figcaption markdown="1">同一个 slack 数值，正负与量级读起来完全不同：正得越多余量越大；接近零说明这条路径已经贴着极限；负值则是违例，报错工具会把它排在最前面。判断该不该动手修，先看它落在哪一档。</figcaption>
</figure>

<figure markdown>
  ![从 slack 到最高频率](../assets/figures/sta/slack-04-fmax.webp)
  <figcaption markdown="1">四条路径的 slack 对比，由最负的一条推出整个设计的 fmax。

  - 四条路径的 slack 摆在一起，最负的那条就是关键路径（图中的 path C，slack 为负）。
  - 由 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ 代入它得到 $T_{\min}=T_{\text{clk}}+0.3\ \text{ns}$，再由 $f_{\max}=1/T_{\min}$ 得到整个设计的最高频率。
  - 一个设计的 fmax 由 slack 最差的那条路径单独决定。
  </figcaption>
</figure>

## 下一步

时序收敛之后，单元位置、时钟树、buffer 都已经定下来，剩下的就是把这些连接真正画成金属。这一节也是本流程里唯一可能「推翻前面结论」的步骤——布线引入的寄生会让 slack 变化，见 [3.4 布线](routing/01-problem.md)。

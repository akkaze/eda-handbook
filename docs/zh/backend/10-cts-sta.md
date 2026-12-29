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
  <figcaption>树根是时钟端口，三级 buffer 展开成分支，叶子是每个触发器的 CK 引脚。右侧两个定义要分清：skew 是叶子之间到达时间的差，latency（insertion delay）是根到叶的绝对延迟。</figcaption>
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
  <figcaption>launch 时钟把数据从 FF1 打出去，经过组合逻辑，在下一个时钟沿被 FF2 采样。路径上四项延迟都要算进去：Tclk2q、Tlogic、两端时钟的到达差 Tskew，以及 FF2 的 setup 要求。</figcaption>
</figure>

$$\mathrm{slack}=\mathrm{required}-\mathrm{arrival},\qquad
\mathrm{required}=T_{\text{period}}+T_{\text{skew}}-T_{\text{setup}}$$

slack 为负就是违例。整条路径上 slack 最小的那条叫关键路径（critical path），所有优化工具都盯着它。`report_checks` 打印的就是某条路径的 arrival、required 与 slack 三元组，外加每一级的增量延迟。

## setup 与 hold：两条方向相反的生死线

setup 与 hold 是同一个触发器对数据的两个要求，方向相反：

<figure markdown>
  ![setup 与 hold 窗口](../assets/figures/fig-setup-hold.svg)
  <figcaption>阴影区是数据必须保持稳定的窗口：时钟沿之前一段是 Tsetup，之后一段是 Thold。数据落在窗口内就是违例；底部红字分别说明「来太晚」与「变太快」两类失败。</figcaption>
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

## 下一步

时序收敛之后，单元位置、时钟树、buffer 都已经定下来，剩下的就是把这些连接真正画成金属。这一节也是本流程里唯一可能「推翻前面结论」的步骤——布线引入的寄生会让 slack 变化，见 [3.4 布线](11-routing.md)。

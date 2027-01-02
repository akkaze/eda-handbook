---
title: "DRV、报告与修违例"
description: "DRV 三类越限的含义、OpenSTA 命令块里每条该看什么、修违例的手段层级，以及插入缓冲器换来的边沿与它的代价。"
---

# DRV、报告与修违例

报告读不懂，多半是没先看那三条硬门槛。这一页从 DRV 开始，再读一份真实报告，最后看修补要动哪一层。

## DRV：先看这三条

设计规则违例（DRV，design rule violation）不是功能错误，但会破坏时序模型的假设：

| DRV | 含义 | 常见成因 |
| --- | --- | --- |
| max_transition | 信号边沿不能太缓 | 驱动太弱、扇出太大 |
| max_capacitance | 单条输出驱动的总电容不能超限 | 一根网挂了太多输入 |
| max_fanout | 单个输出的扇出数上限 | 复位/使能信号扇出过宽 |

DRV 通常在时序报告里附带出现（`-fields` 打印出 slew 与 cap，前者指边沿转换时间、后者指负载电容），`report_check_types -violators` 能一次性列出所有越限项。修 DRV 往往顺手就修好了时序：插 buffer、拆负载、换强驱动，三件事同时改善边沿与延迟。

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

## 报告背后：Sta 的装配与增量更新

`report_checks` 只是外壳，背后是 OpenSTA 的 `Sta` 对象：它是唯一的总控入口，把网表、时序图、SDC、搜索引擎与延迟计算装配到一起。

<figure markdown>
  ![Sta 的装配：StaState + makeComponents()](../../assets/figures/sta/sta-10-components.webp)
  <figcaption markdown="1">`Sta` 继承 `StaState`，`makeComponents()` 按依赖顺序把六个组件装上去。</figcaption>
</figure>

- `StaState` 只持组件指针：`network_` / `graph_` / `sdc_` / `search_` / `dcalc_` / `parasitics_`。
- `Sta::makeComponents()` 按依赖顺序装配：Network → Graph → Sdc → Search → Dcalc → Parasitics；每个 `make*Component()` 都是虚函数，派生类可以替换任意一个。
- `Network` 是抽象适配器：外部网表继承它就能接入，不必复制数据；所有 Tcl 命令都先转到 `Sta`，再由它分派。

装配好之后，真正省时间的是增量更新：某个量变了，只有依赖它的那部分路径作废。

<figure markdown>
  ![观察者驱动的增量更新](../../assets/figures/sta/sta-11-observer-update.webp)
  <figcaption markdown="1">`updateTiming()` 之后，三个观察者各自把失效范围交给搜索引擎。</figcaption>
</figure>

- `StaDelayCalcObserver`：`delayChangedFrom` → `requiredInvalid`，某段延迟变了，受影响的 required 作废。
- `StaSimObserver`：`valueChangeAfter` → 失效延迟与到达，输入值变化后只重传这一段。
- `StaLevelizeObserver`：`levelsChangedBefore` → search 失效，层级真的变了才重排搜索。
- 结果是局部重算而不是全量重跑：改一个单元、加一根线，不必把整块芯片重算一遍。

## 修违例的手段

| 手段 | 作用 | 代价 |
| --- | --- | --- |
| 降频（拉长周期） | 增大 required，直接消除 setup 违例 | 性能下降，等于改需求 |
| 加流水线（pipeline） | 把长组合路径切成两段 | 增加寄存器与延迟周期 |
| resize / 换 LVT 单元（low-Vt，低阈值电压单元：阈值低所以更快，代价是漏电大） | 减小时延，边沿更陡 | 面积与漏电上升 |
| 插 buffer | 打断长线、增强驱动 | 面积与功耗上升，可能引入新的 skew |
| 缩短物理距离 | 布局上把相关单元拉近 | 受 floorplan 约束 |
| 减少 fanout | 拆分高扇出网 | 增加单元数 |

修违例的本质是在「性能、面积、功耗」之间换筹码，没有免费的选项。

## 缓冲器：驱动能力与修违例

上面表格里「插 buffer」出现得最频繁，但它改变的不是路径有多长，而是前级看到多少电容、边沿有多陡。

<figure markdown>
  ![驱动能力：把边沿变陡](../../assets/figures/clock/clock-fix-01-drive-strength.webp)
  <figcaption markdown="1">负载电容固定时，驱动电流越大、充放电越快：弱驱动的输出转换时间 $t_r$ 长，强驱动短。</figcaption>
</figure>

- 下半部分用三级反相器说明分级放大——前级小、后级大，输出电流逐级增强，把边沿变陡，后级的输入转换时间与延迟一起下降。

<figure markdown>
  ![缓冲器能解决与不能解决的时序问题](../../assets/figures/clock/clock-fix-02-what-buffers-fix.webp)
  <figcaption markdown="1">左栏是插 buffer 能解决的四类：扇出过大（前级只驱动一个输入）、负载被隔离、长线转换太慢（分级放大让边沿变陡）、时钟偏斜过大（对称网络使各分支到达时间接近）。</figcaption>
</figure>

- 右栏是它解决不了的：逻辑级数太多、异步跨域、hold 违例（信号来得太快，需要的是加延迟而不是加驱动），以及面积与功耗预算——每个缓冲器都要占面积、吃功耗。

图底的判断标准值得记：先看违例来自负载与偏斜，还是来自逻辑结构与跨域。前者插 buffer 有效，后者只能改结构。

## 下一步

修违例的代价最终落在功耗与时钟上，见 [3.3.3 门控、时钟树与 slack](03-clocks.md)。

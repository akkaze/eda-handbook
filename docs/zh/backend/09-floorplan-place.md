---
title: 布局规划与布局
description: 从 die 与 core 的尺寸一路讲到 global placement 与 legalization：HPWL 目标函数、行式布局的几何约束、四种主流算法，以及 OpenROAD 里可以逐条敲的命令。
---

# 布局规划与布局

布线之前，先得给网表里每个单元一个坐标。这件事听起来只是「摆位置」，实际却决定了后面所有步骤的上限：线太长，时序修不回来；挤得太密，布线器无论怎么拆线重布都出不来；pin 放错边，信号要绕半圈芯片。

这一节先写清布局要优化什么、受什么几何约束，再给出一条可复制的 OpenROAD 命令链。

## 布局在解什么问题

输入是门级网表与每个单元的尺寸（宽高来自 LEF，即 library exchange format，单元的抽象几何：外框尺寸与引脚位置），输出是每个单元的 $(x,y)$（以及是否镜像）。要求同时满足四件事：线长短、时序好、拥塞低、密度合理。它们互相冲突——把逻辑相关的单元挤在一起能缩短线长，但会把局部密度推到布线器无法承受。

最常见的写法是把线长当目标、把密度当惩罚：

$$\min \; \mathrm{HPWL}(P) \;+\; \lambda \cdot \mathrm{density\_overflow}(P)$$

其中 $P$ 是所有单元的位置，$\lambda$ 是罚因子（实际工具里这个系数会在迭代中从小到大逐步加大）。线长用半周长线长（HPWL，half-perimeter wirelength）近似：一个网的所有端点撑出一个包围盒，宽加高就是它的估计长度。

<figure markdown>
  ![HPWL 包围盒示意](../assets/figures/fig-hpwl.svg)
  <figcaption markdown="1">浅色虚线框是这 5 个单元所在网的包围盒；HPWL 只由最左/最右、最上/最下的端点决定，中间的点再怎么移动都不改变结果。右下角是单个网与全局总长的定义。</figcaption>
</figure>

$$\mathrm{HPWL}(n)=\bigl(\max_{i\in n}x_i-\min_{i\in n}x_i\bigr)+\bigl(\max_{i\in n}y_i-\min_{i\in n}y_i\bigr),\qquad
\mathrm{Total}=\sum_{n}\mathrm{HPWL}(n)$$

HPWL 是真实布线长度的下界（真实走线要绕障碍、要打孔），但它可微、可快速重算，所以几乎所有布局器都用它当代理目标。

纯线长最优不等于时序最优。因此工业布局器还会给网加权重：落在关键路径上的网权重加大，让布局偏向于把它们拉近，这一步叫时序驱动布局（timing-driven placement）。本例只有两级逻辑、没有真正的关键路径，权重全为 1，可以当成纯线长问题看。

<figure markdown>
  ![从 Floorplan 到 GDSII 的技术全景](../assets/figures/flow/flow-01-tech-panorama.webp)
  <figcaption markdown="1">从 Floorplan 到 GDSII，一共三次细化、两种文件格式与三类验证。</figcaption>
</figure>

- 五步：平面规划 → 全局布线 → 详细布线 → 时序/功耗/寄生收敛 → Sign-off（签核，交付流片前的最终确认）物理验证。
- 输入是三样：PDK 定规则、LEF 给接口、网表给连接关系。
- DRC（design rule check，设计规则检查）、LVS（layout versus schematic，版图与原理图一致性检查）、STA（static timing analysis，静态时序分析）三类检查贯穿全程，最后交出 GDSII 版图。

## 行式布局：row、site、core、die

标准单元只能落在行（row）上，行由 site 拼成，行与行之间留出布线资源和电源轨。于是布局的搜索空间是一个被切碎的网格，而不是连续平面。四个几何量要先分清：

| 概念 | 含义 | 谁决定 |
| --- | --- | --- |
| die | 整块芯片的边界，含 IO 环与 seal ring | floorplan 时给定 |
| core | 真正放单元的区域，die 内缩一圈 | `core_space` 或 IO 高度 |
| utilization | 单元总面积 / core 面积 | 你设定，通常 40%~70% |
| aspect ratio | core 高 / 宽 | 你设定，形状偏好 |

$$\mathrm{utilization}=\frac{\sum_{c}\mathrm{area}(c)}{\mathrm{area(core)}}$$

全局布局（global placement）允许单元重叠、坐标连续；最后要做合法化（legalization），把每个单元吸附到最近的合法 row/site 位置并消除重叠。吸附产生的位移会抬高 HPWL，所以「全局布局很美、合法化后崩掉」是常见现象——这也是为什么工具要先做详细布局（detailed placement，合法化之后在行内做小范围挪动，再缩短一轮线长）再报告指标。

### 合法化在做什么

合法化是一段可以三句话讲完的过程：

1. 把每个单元按全局布局给的 $x$ 排序，从左到右塞进最近的 row，遇到空间不够就沿该行平移；
2. 若整行塞满，把部分单元推到相邻行（可能需要重新确定行高内的 y）；
3. 重复直到没有重叠，并把位移总量作为代价报告出来。

$$\Delta \mathrm{HPWL}=\mathrm{HPWL}\bigl(P_{\text{legal}}\bigr)-\mathrm{HPWL}\bigl(P_{\text{global}}\bigr)$$

这个差值越小，说明全局布局越「实」；差值大往往意味着核心区太小、行内可用空间碎，或者某几行的单元被推得过远。

## 拥塞：布局器唯一能提前看到的布线信号

布线器事后才知道哪条通道会堵，布局器则用一个粗网格提前估算。core 被切成若干方形单元（gcell），每个 gcell 有固定的布线容量（容量来自可用层数、track 数、方向），所有穿过它的网的需求加起来就是一格的需求：

$$\mathrm{overflow}(g)=\max\bigl(0,\;\mathrm{demand}(g)-\mathrm{capacity}(g)\bigr),\qquad
\mathrm{total\;overflow}=\sum_{g}\mathrm{overflow}(g)$$

全局布线报告里的「溢出热区」就是那些 overflow 很大的 gcell。布局阶段能做的是把这些区域附近的单元摊开——降低局部 pin 密度比事后修补便宜一个数量级。

## 布局规划的四件事

布局规划（floorplan）是布局之前的「定场地」，四件事必须在这时做完：

1. **die / core 尺寸与利用率**：太大浪费面积与线长，太小布不通。
2. **IO pin 放置**：`place_pins` 把顶层端口分配到 core 边界上。pin 同侧太密会直接制造局部拥塞；本例只有 5 个输入 1 个输出，几乎不用管，真实设计要限制每边的 pin 密度。
3. **宏单元（macro）摆放**：本例没有 macro，所以这一步是空的。一旦有 SRAM，就必须手工摆——macro 是硬矩形，不能旋转成任意角度，且它的 pin 常常只在一侧；摆错位置会让周围一圈单元全部绕远路，而自动布局器对 macro 的处理远不如对标准单元成熟。
4. **PDN（power delivery network，供电网络）初版**：电源网格（power grid）此时就要铺出来，至少要有 stripe 与 follow-pin 的 ring，否则后面标准单元没有电源可接。PDN 占用的金属会挤压信号布线资源，所以它越早定越好。

!!! note "先有场地，再有优化"
    floorplan 定下的 die 尺寸、pin 位置、macro 坐标，后面所有步骤都只能在这个框架里做微调。返工到 floorplan，等于把布局、CTS、布线全部重跑一遍——这是后端最贵的一种返工。

<figure markdown>
  ![同一设计的三次细化](../assets/figures/place/place-refine-01-three-views.webp)
  <figcaption markdown="1">同一个设计的三次细化：平面规划定位置，全局布线定方向，详细布线定线宽。</figcaption>
</figure>

- Floorplan 决定芯片尺寸、功能块位置、PAD（焊盘，对外连接的金属开窗）与供电环，输出块级网表与面积估计。
- Global Routing 决定每层金属的走向与大致路径，输出布线需求分配，尚未定线。
- Detailed Routing 决定具体线宽、层分配与通孔位置，输出可制造的金属版图。

## 算法谱系

| 方法 | 核心思想 | 适用场景 | 代表 |
| --- | --- | --- | --- |
| 模拟退火（simulated annealing） | 随机交换位置，按温度接受劣解 | 古典布局、FPGA（单元少、离散） | TimberWolf、VPR |
| 二次规划 + 解析 spreading | 先解二次线长模型得到连续解，再用电场/密度力把单元推开 | 大规模标准单元，工业主流 | ePlace、RePlAce |
| 力导向 | 把网当成弹簧，平衡弹力与斥力 | 中小规模、需要平滑收敛 | Kraftwerk 系 |
| 非线性优化 | 直接对 HPWL 的平滑近似做 Nesterov 梯度下降 | 现代解析布局器内核 | 多数商用工具的 GPL 内核 |

它们共享同一个骨架：忽略重叠求解 → 度量密度溢出 → 加惩罚再解 → 直到溢出发散被压到阈值以下，最后交给合法化。差别主要在「怎么度量密度」和「用什么优化器」。

!!! note "参考项目：RustROAD 的布局，正好把表里前两行各占一段"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) 的 RustROAD 是纯 Rust 的开源 ASIC 后端，它的布局分两段走：macro 先做多级数据流聚类，再跑模拟退火，代价是 $C=\mathrm{HPWL}+w_1\cdot\mathrm{halo}+w_2\cdot\mathrm{overlap}$——halo 是 macro 周围不许放标准单元的禁区，被 macro 横跨的行还要切断；标准单元则用 ePlace，把「密度均匀」写成静电场 $\min_q W(q)+\lambda\int(\rho-\rho_{\text{target}})^2$，力是 $F=-\nabla W-2\lambda(\rho-\rho_{\text{target}})$，收敛后再合法化到行与槽位（文档给的局部合法化时间是 30 µs 以内）。
    有个细节值得和下面那张退火图对照：退火的随机性没有被消除，而是被固定成常量种子（SplitMix64），所以同一份网表加同一组参数给出逐 DBU 相同的结果——签核流程要可复现，随机种子就不能留成「运气」。它的几何全部是 i64 DBU（database unit，数据库最小长度单位，坐标用整数存），画布、行、坐标都没有浮点，这是同输入必同输出的另一半前提。文档给出的实测是：相比手工放置参考，HPWL 改善 2.0%~25.5%，$f_{\max}$ 提升 18.0%~19.9%。

解析法给全局、退火给局部，这个分工在实现里就是三个阶段。

<figure markdown>
  ![布局三阶段：解析、退火、阈值接受](../assets/figures/place/anneal-01-three-stages.webp)
  <figcaption markdown="1">三阶段布局的流水线，右侧给出三阶段共用的布局代价。</figcaption>
</figure>

- B1 全局解析布局用连续优化求 $\min\sum_e w_e\cdot\text{HPWL}(e)$，快速得到单元的大致区域。
- B2 模拟退火用概率 $P=\exp(-\Delta C/T)$ 接受劣解，随温度 $T_{k+1}=\alpha\cdot T_k$ 下降逐步收敛。
- B3 阈值接受细化（Wander）确定性地接受 $\Delta C\le\theta$ 的移动，做最后一轮微调，避免退火早熟。
- 右侧的布局代价为 $C=\lambda_{\text{area}}\cdot C_{\text{area}}+\lambda_{\text{wl}}\cdot C_{\text{wirelength}}+\lambda_{\text{timing}}\cdot C_{\text{timing}}+\lambda_{\text{cong}}\cdot C_{\text{cong}}$，其中时序权重 $w_c$ 由关键路径 slack 决定。

<figure markdown>
  ![模拟退火内循环](../assets/figures/place/anneal-02-inner-loop.webp)
  <figcaption markdown="1">模拟退火内循环的单步流程，右侧列出三个关键参数。</figcaption>
</figure>

- 内循环的每一步：随机选一个单元、随机移到新位置，算 $\Delta C=C(S')-C(S)$。
- $\Delta C\le0$ 直接接受，否则以概率 $P=\exp(-\Delta C/T)$ 接受——这就是退火能跳出局部最优的原因。
- 跑满内循环步数后降温 $T\leftarrow\alpha\cdot T$（$\alpha\approx0.95$），到 $T<T_{\min}$ 或长时间无改进就终止。
- 右侧三个关键参数：$T_0$ 使初始接受率约 0.8、$T_{\min}$ 是终止温度、$N_{\text{inner}}$ 是每个温度下的内循环步数。

<figure markdown>
  ![温度下降时的布局演变](../assets/figures/place/anneal-03-temperature.webp)
  <figcaption markdown="1">同一组单元在四个温度下的布局：高温时移动几乎全被接受，布局在解空间里大范围游走；随温度下降，劣解被接受的概率变小，布局从分散逐渐聚成簇；低温时只接受改进，最终收敛成一个局部最优解。</figcaption>
</figure>

- 这张图解释了一件事：退火的结果依赖于降温曲线与随机种子，同一份网表跑两次可能得到不同布局。

## OpenROAD 里走一遍

```tcl
# 读库与设计：单元有了尺寸，网表有了连接
read_lef  $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef
read_liberty $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog netlist/and_or.v
link_design and_or

# 定 die/core：目标利用率 40%、长宽比 1、core 四周留 2 µm；应打印出 core 与 die 的边长
initialize_floorplan -utilization 40 -aspect_ratio 1 -core_space 2 -site sky130_fd_sc_hd

# 把顶层端口放到边界上：水平边用 met3、垂直边用 met2；应打印 6 个 pin 的坐标
place_pins -hor_layers met3 -ver_layers met2

# 全局布局，目标密度 0.5；日志里 HPWL 逐轮下降，最后报告 overflow 接近 0
global_placement -density 0.5

# 合法化 + 详细布局：单元吸附到 row/site，不再重叠
detailed_placement
optimize_mirroring          ;# 翻转单元以减少 pin 到 pin 的绕线

# 自检：应报告 "no overlaps" 之类的通过信息
check_placement

# 面积与利用率汇总：与 floorplan 设定的 40% 对比
report_design_area
```

上面是脚本骨架，实际使用时变量与路径按你自己的目录替换。本例只有 5 个单元，布局几乎瞬间结束；同样的命令放到几万个单元的设计上要跑几分钟到几十分钟，日志里能看到 overflow 从百分之几降到 0.1% 以下的过程。

## 看哪些指标

| 指标 | 含义 | 不达标会怎样 |
| --- | --- | --- |
| HPWL | 所有网的包围盒总长 | 线太长，时序与功耗都变差 |
| utilization | 单元面积 / core 面积 | 过低浪费面积；过高没有布线空间 |
| pin density | 每个 gcell 内的引脚数 | 局部无法出线，布线器直接放弃 |
| congestion overflow | gcell 需求容量 − 可用容量 | 详细布线出 DRC，或长时间不收敛 |

「布局不好布线会怎样」有很具体的表现：全局布线报告里出现红色的溢出热区，详细布线跑几小时还在拆线重布，最后 `route_drc.rpt` 里全是 spacing violation。这时回去调布局，比在布线阶段硬修便宜得多。

!!! warning "利用率不是越高越好"
    超过 85% 的利用率通常意味着布线器没有绕行余量，即使勉强收敛，DRC 也难清干净。教科书式的做法是留 30%~50% 的白空间；面积压力大时，宁可缩小 die 再降利用率，也不要在一个过大的 die 上堆满单元。

## 本例的场地有多小

5 个标准单元意味着 core 里只有 5 个矩形：`nand2` 与 `inv` 都是几个 site 宽，`dfxtp` 宽一些。按 0.46 µm 的 site 与固定行高算，它们能塞进一行还有富余。`initialize_floorplan` 仍会按 40% 利用率给出一个最小边长，此时实际面积往往由电源环与 pin 的最小间距决定，而不是由单元面积决定。

这解释了一个初学者常见的困惑：为什么小设计跑出来的 core 面积远大于「单元面积之和」。真实设计里 floorplan 的约束来自 IO 数量与 macro 位置，本例没有这些约束，所以数字看起来只是「够放下」。

!!! tip "把 -density 当成旋钮来理解"
    `global_placement -density 0.5` 的含义是「让每个 gcell 的单元占用率趋向 0.5」。调高它，单元更紧凑、HPWL 更小，但 overflow 上升；调低它则相反。经验起点是 0.5~0.65，最终值以布线器给出的拥塞报告为准。

## 布局如何决定布线的难度

布局不是「把单元摆开」，而是把布线问题提前定死：坐标决定线长，密度决定拥塞，时钟位置决定 skew。

<figure markdown>
  ![例子：布局如何影响布线](../assets/figures/place/place-impact-01-example.webp)
  <figcaption markdown="1">同一份网表在三种布局下对布线的影响，底部给出半线长的度量。</figcaption>
</figure>

- 布局 A 紧凑，$HPWL=2$，几乎零扩展，可以直接布通。
- 布局 B 分散，$HPWL=4$，是 A 的两倍。
- 布局 C 高密度打包，连线从一小块区域集中涌出（$\text{demand}=12$、$\text{capacity}=4$、拥塞比 $3$），要靠多轮协商把线推出，推不出就触发拆线重布。
- 最下面的半线长的度量是 $\text{HPWL}(e)=(\max x-\min x)+(\max y-\min y)$，它越大，启发值 $h$ 越大，开放集里要扩展的节点越多。

<figure markdown>
  ![布局是布线的初始条件](../assets/figures/place/place-impact-02-initial-conditions.webp)
  <figcaption markdown="1">四条因果链</figcaption>
</figure>

- 单元坐标决定线长（HPWL，坐标越分散搜索空间越大）；打包密度决定拥塞热点（引脚密集区域的 demand 远超 capacity）；时钟布局决定 skew（时钟源位置偏了，偏斜吃掉时序预算，关键线被迫抢资源）；时序权重决定布线优先级（时序驱动布局把关键单元拉近，关键线更容易布通）。

- 底注一句总结：布局布得好，协商轮次少、拆线重布少、时序易收敛。

<figure markdown>
  ![布局、协商拥塞与拆线重布如何联动](../assets/figures/place/place-impact-03-feedback-loop.webp)
  <figcaption markdown="1">把三者放进一张图</figcaption>
</figure>

- 布局给出初始条件（坐标、打包密度、时钟位置、时序权重），布线主循环在其上跑「协商拥塞（抬价改道）」与「拆线重布（直接腾资源）」两套机制，每轮统计 $over(n)$ 与 slack；跑完还可以把拥塞与时序反馈回去重新布局或调整网线权重，形成闭环。

- 三者共享同一套资源统计。

<figure markdown>
  ![后端流程为什么是一张网](../assets/figures/flow/flow-02-backend-net.webp)
  <figcaption markdown="1">后端不是一条直线：每一步的解都变成下一步的约束，任一指标不过就弹回上游。</figcaption>
</figure>

- 十步：综合与 DFT（design for test，可测性设计：插入扫描链等结构，让芯片能被测试）→ Floorplan → Placement → CTS → Routing → PEX（parasitic extraction，寄生提取：把版图几何换成 RC）→ STA → DRC/LVS → 功耗与 IR Drop（电流在电源网格电阻上的压降，会压低局部 $V_{DD}$ 使延迟变慢）→ Sign-off。
- 反馈回路：拥塞严重回 Floorplan 加通道、skew 太大重建时钟树、IR Drop 超限加宽电源网络、时序不收敛回头调约束。
- 三条根因：局部最优不等于全局最优、每一步都在用估算模型、指标互相拉扯（加缓冲修时序，功耗与面积随之上升）。

## 下一步

单元位置定了，但此时时钟还是理想网络：工具假设时钟沿同时到达所有触发器。真实芯片里时钟要走线、要过缓冲器，于是有了延迟差。下一节处理这件事，并顺手把时序分析方法讲清楚，见 [3.3 时钟树综合与时序分析](cts-sta/01-clock.md)。

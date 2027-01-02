---
title: "nextpnr：位流与内部三阶段"
description: "位流把「配置语义」翻译成「比特坐标」：.asc 与 .bin 装的是同一批配置位、ConfigBit 只是 tile 位图里的一格，以及 pack、place、route 三个阶段各自做什么。"
---

# nextpnr：位流与内部三阶段

位流与三阶段是同一件事的两面：文件里写的是 bit，工具里走的是 pack、place、route。

## 位流里到底写什么

`.asc` 是文本、`.bin` 是打包后的二进制，两者携带的配置位完全一样。另一种容器形式把这件事讲得更清楚：位流生成本质上就是把「配置语义」翻译成「比特坐标」。

<figure markdown>
  ![Pip 开关与 LUT4 / DFF 需要置位的比特，ConfigBit 是 tile 位图中的一个格子](../../assets/figures/reticle/reticle-18-configbit-coord.webp)
  <figcaption markdown="1">LUT4 与 DFF 只占选中原语时需要置位的那几位，常开连接干脆不需要配置位；`ConfigBit (row, col)` 最终只是 tile 位图里的一格。</figcaption>
</figure>

比特流模块只按坐标写位，不理解位的含义；语义全在架构数据库那边。

<figure markdown>
  ![ConfigEntry::Cell / Tied / PipDecl.bits 归一到 ConfigBit，以及 RTBS 文件格式](../../assets/figures/reticle/reticle-19-configbit-to-bit.webp)
  <figcaption markdown="1">语义侧三种来源（`ConfigEntry</figcaption>
</figure>

- :Cell`、`ConfigEntry::Tied`、`PipDecl.bits`）归一到 `ConfigBit (row, col)`，落进「行主序、每字节低位优先」的 tile 位图
- 右侧是 RTBS 布局：4 字节魔数、1 字节版本、device 字符串、tile 数量，每个 tile 再写坐标、keyword、位图行列与 `rows × cols / 8` 字节数据。

<figure markdown>
  ![比特流生成：从 Placement 与 Pip 集合收集 ConfigBit，输出 .asc 与 RTBS](../../assets/figures/reticle/reticle-20-bitstream.webp)
  <figcaption markdown="1">收集阶段：按 Arch 查表，摆进位图。</figcaption>
</figure>

- 输入是 Placement（Cell → Site，如 `INIT`）与每条 net 的 pip 集合。
- `BelDecl.ConfigEntry` 给出该 BEL 上原语对应的位，`PipDecl.bits` 给出使用该 pip 需置位的位。
- 结果按 `bit_rows × bit_cols` 摆进该 tile 的位图。

输出两种形式：IceStorm 风格的 `.asc` 文本，以及带 `magic: RTBS` 头的二进制容器（小端序、行主序、低位优先）。生成器不需要理解 LUT 或 Pip 的语义，只按 `ConfigEntry` 与 `Pip.bits` 写入——上面第 3 步的 `icepack` 做的正是同一件事，只是它面对的是已知的器件格式。

## 内部三阶段：pack、place、route

nextpnr 的日志是分阶段的，每一段对应上一章的一个概念：

| 阶段 | 做什么 | 日志里看什么 |
| --- | --- | --- |
| pack | 把 LUT、FF、进位链打包成器件原语（逻辑单元、IO 单元、BRAM） | `Packing ...` 系列行，最后给出 `Packed logic cells` 之类的条数 |
| place | 决定每个单元放在阵列的哪一格；模拟退火加时序驱动 | `Placing N cells`，随后是退火过程与合法性检查结果 |
| route | 在可编程互连上为每条 net 找一条通路 | `Routing ... arcs`、`Routing complete`，失败时会报未布通的 net 数 |

place 是全局优化问题：单元之间的连接越短，互连延迟越小。nextpnr 默认用模拟退火（simulated annealing），靠扰动—评估—接受/拒绝逐步降低代价函数，代价里同时含线长与时序。可以用 `--placer` 换算法，但不同架构插件支持的取值不同，以 `nextpnr-ice40 --help` 的输出为准。

route 更接近图搜索：把互连资源建成一张带容量的图，为每条 net 搜路径。iCE40 提供两套布线器，`--router router2` 用另一套算法，在拥塞高的设计上有时结果更好，但更慢。

这张图在 nextpnr 里落在两张表上：架构侧是扁平的 POD 表，搜索侧是逐 pip 的可用性判定。

<figure markdown>
  ![Bel / Pip / Wire 的物理编码与 router1 的冲突处理](../../assets/figures/nextpnr/nextpnr-03-bel-pip-wire.webp)
  <figcaption markdown="1">逻辑端口经 `wires[]` 落到 tile 内 wire，pip 构成有向互连，冲突判定交给架构代码。</figcaption>
</figure>

- 架构侧（chipdb，chip database，器件数据库）：`BelInfoPOD`（POD：plain old data，扁平纯数据结构）记 `name` / `type` / `bel_bucket` / `ports[]` / `wires[]` / `site` / `category`
- `PipInfoPOD` 记 `src_index` / `dst_index` / `site` / `bel` / `pseudo_cell_wires`
- `TileWireInfoPOD` 记 `pips_uphill` / `pips_downhill` / `bel_pins`。
- 逻辑到物理：BEL 端口 `p` 经 `wires[p]` 落到 tile 内 wire `i`，pip 是有向互连（`src=i, dst=j`），`bel_pins` 是反索引。
- 搜索侧（router1）：A\*（A-star，带启发式估价的最短路搜索）波前扩展，每个候选 pip 都要过 `checkPipAvail(pip)`；`switches_locked[switch_index]` 处理多条 net 争用同一比特流的冲突。
- 冲突规则完全由架构代码定义（`FLAG_ROUTETHRU`、`bel_carry` 约束）；不可用时走 `getConflictingPipNet(pip) → ripup_net` 拆线重试，核心不硬编码物理冲突判定。

<figure markdown>
  ![FPGA 流程](../../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">跑完一次就可以把日志对回这张图：你看到的每一段 Info 就是图里的一个方框。</figcaption>
</figure>

打包这一步决定了后面布线有多难，值得多看两张图。

<figure markdown>
  ![打包密度：打包阶段的局部属性](../../assets/figures/fpga-pack/fpga-pack-01-density.webp)
  <figcaption markdown="1">打包阶段的位置与输出、密度的定义，底注点出引脚瓶颈。</figcaption>
</figure>

- 打包在综合之后、布局之前：把 LUT、FF、进位链、MUX 这些细粒度单元塞进 SLICE（一个可容纳若干 LUT 与 FF 的逻辑槽位）、IO、EBR（embedded block RAM，ECP5 里的块 RAM）、DSP 等基本物理资源（BEL），输出是每个 BEL 里装了哪些逻辑单元；布局才决定每个单元的坐标。
- 密度定义成 $\rho(R)=\text{已占用的 BEL 数}\div\text{区域 }R\text{ 的 BEL 总数}$，也可以按资源分别算 $\rho_{\text{LUT}}$、$\rho_{\text{FF}}$、$\rho_{\text{pin}}$。
- 底注是本图的关键：$\rho_{\text{pin}}$ 往往比 $\rho_{\text{LUT}}$ 更早成为瓶颈——逻辑能塞得很满，可引出的物理引脚是有限的。

<figure markdown>
  ![引脚瓶颈：为什么打包密度影响布线](../../assets/figures/fpga-pack/fpga-pack-02-pin-bottleneck.webp)
  <figcaption markdown="1">以 ECP5 的一个 SLICE 为例（数字为示意），说明引脚密度如何变成拥塞热点。</figcaption>
</figure>

- 低密度打包 $\rho=0.25$ 时只有一个 LUT 用 F0 引出，其余引脚空闲，布线宽松。
- 高密度打包 $\rho=1.0$ 时四个输出引脚全被占满，四根网线必须从同一个 SLICE 引出。
- 于是 $\text{pin\_density}(R)=\text{从 }R\text{ 引出的网线数}\div\text{pin\_capacity}(R)$ 升高，大量网线从同一小区域涌出，demand/capacity 飙升，成为拥塞热点。

两张图接着说明「密度不是越高越好」，以及同一个网表换一种打包会差多少。

<figure markdown>
  ![打包密度的两面性：太稀和太密都坏](../../assets/figures/fpga-pack/fpga-pack-03-density-tradeoff.webp)
  <figcaption markdown="1">三档打包密度的对比，底部的打包目标同时约束面积、线长与拥塞。</figcaption>
</figure>

- 太低（$\rho\approx0.2$）时资源浪费、单元分散，网线变长、HPWL（half-perimeter wirelength，半周长线长）增大、搜索空间变大，延时跟着上升。
- 适中（$\rho\approx0.6-0.8$）时资源利用率与引脚压力平衡，线长合理、局部拥塞可控，布线协商轮次少、收敛平稳。
- 太高（$\rho\approx1.0$）时引脚成为瓶颈，$over(n)$ 集中在少数区域，协商轮次与拆线重布都变多，时序恶化。
- 底部的打包目标同时约束面积、线长与拥塞：$\min\ \lambda_{\text{area}}\cdot\text{used BEL}+\lambda_{\text{wire}}\cdot\text{HPWL}+\lambda_{\text{cong}}\cdot\sum\text{pin\_density}(R)$。

<figure markdown>
  ![同一个网表，两种打包](../../assets/figures/fpga-pack/fpga-pack-04-two-packings.webp)
  <figcaption markdown="1">4 个 LUT、每个输出都要送到 SLICE 外部</figcaption>
</figure>

- 打包 A 把四个 LUT 塞进同一个 SLICE0，四个输出挤在 F0~F3 上，出 SLICE 的通道 $\text{demand}=4$、$\text{capacity}=2$、$over=2$，四根线被迫分散绕行；打包 B 分成两个 SLICE，每个只需引两根，$\text{demand}=2$、$\text{capacity}=2$、$over=0$。

- 同样的 4 个 LUT、同样的网线，打包 B 的布线难度远低于 A。

## 下一步

接下来读输出：时序报告怎么读、布局图怎么看，再和 ASIC 对照一遍，见 [4.2.3 读懂输出与 ASIC 对照](03-reading.md)。

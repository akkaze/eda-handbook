---
title: 用 nextpnr 走完一条流程
description: 从 Yosys 的 JSON 网表与 PCF 约束出发，用 nextpnr-ice40 完成打包、布局与布线，读出时序报告并打包成位流文件。
---

# 用 nextpnr 走完一条流程

上一章讲了 FPGA 内部的 LUT 与互连；这一章把它们跑起来。工具是 nextpnr：它接收 Yosys 写出的 JSON 网表，输出一个描述配置位的 `.asc` 文件。中间三个阶段的日志，正是上一章那些结构在真实工具里的样子。

## 一、先跑起来

这一组走完从网表到配置位流：工具定位、约束文件、四行命令，以及中间那三个阶段的内部结构。

### nextpnr 的定位

nextpnr 是 YosysHQ 维护的通用 FPGA 布局布线器（place & route）。“通用”体现在它的架构（arch）插件机制：同一套核心代码，配不同插件就能处理不同厂商的器件。它取代了早期的 arachne-pnr，目前仍在活跃开发。

| 架构插件 | 命令 | 器件族 | 约束文件格式 |
| --- | --- | --- | --- |
| iCE40 | `nextpnr-ice40` | Lattice iCE40（LP/HX/UP 系列） | `.pcf`（physical constraints file） |
| ECP5 | `nextpnr-ecp5` | Lattice ECP5 | `.lpf`（Lattice preference file） |
| Nexus | `nextpnr-nexus` | Lattice Nexus（Certus-Nexus） | `.pdc` |
| Gowin | `nextpnr-himbaechel` | Gowin GW1N/GW2A 等 | `.cst`，通过 `--vopt cst=<file>` 传入 |
| Generic | `nextpnr-generic` | 自定义/教学用架构 | 由架构插件自行约定 |

!!! note "输入只有两样东西"
    一是 Yosys `write_json` 出来的 JSON 网表（有哪些单元、怎么连），二是约束文件（哪个端口绑到哪个物理引脚、时钟频率多少）。没有版图，没有 LEF，没有 Liberty——FPGA 的资源是固定的，不需要“选单元”。

#### 同一份网表，两条出路

把工具链换个组织方式，架构插件这一步可以提前：综合完先决定由谁收尾。reticle 的 `synthesize_for` 就是这样分叉的。

<figure markdown>
  ![reticle FPGA 后端流程图：综合、导出与自研后端两条路径](../assets/figures/reticle/reticle-01-backend-flow.webp)
  <figcaption markdown="1">`synthesize_for` 把 IR 展平、综合、映射到 LUT 后清理重命名，输出器件原语网表；此后分成 out 路径（`export_nextpnr()` / `export_vendor()` 交给 nextpnr、Vivado）和 through 路径（Arch 指导的 `place_and_route()`）。</figcaption>
</figure>

两条路径共用同一份器件原语网表，区别只在谁来收尾：through 路径还要 `place::place()`、`route::route()`、`bitstream::generate()` 三步。本章走的是 out 路径——nextpnr 接手网表。

#### 一个 arch 插件里装的是什么

「arch 插件」听起来抽象，落到实处就是一份器件数据库：每种原语、每根 wire、每个开关，以及它们对应的比特位置。上面那种实现把它写成 `.arch` 文本，解析进内存。

<figure markdown>
  ![`device.rs` 中的 Arch、TileType、BelRole、BramModeLayout、WireDecl/PipDecl](../assets/figures/reticle/reticle-05-device-rs-types.webp)
  <figcaption markdown="1">`Arch` 持 `parts`、`grid: (width, height)`、`tile_types: Vec<TileType>`；`TileType` 的 `bit_rows / bit_cols` 决定该 tile 位图大小；`BelRole` 用枚举为 BEL 赋语义角色（Lut、Mmcm、Bscan、Icap 等）。</figcaption>
</figure>

<figure markdown>
  ![`.arch` 关键字与内存类型的对应表](../assets/figures/reticle/reticle-06-arch-decl-to-type.webp)
  <figcaption markdown="1">每个 `.arch` 关键字都落到一个内存类型：`device / arch` → `Arch`，`tile` → `TileType`，`wire` → `WireDecl`，`bel` → `BelDecl`（含 kind 与 role），`pip` → `PipDecl`，`config` / `tied` → `ConfigEntry`。</figcaption>
</figure>

<figure markdown>
  ![Arch 与 TileType 的字段结构](../assets/figures/reticle/reticle-07-arch-tiletype-blueprint.webp)
  <figcaption markdown="1">`.arch` 刻意扁平：成员之间用显式的 tile type 名称互相引用。`TileType` 下是三类成员 `wires` / `bels` / `pips`，wire 的 `span` 还能跨 tile 延伸，如 `span 4 0` 向列方向延伸 4 个 tile。</figcaption>
</figure>

<figure markdown>
  ![三种架构描述对应的 tile type 数量](../assets/figures/reticle/reticle-12-tiletype-count.webp)
  <figcaption markdown="1">`tile_types.len()` 只由文件里的声明条目数决定：合成测试架构只有 1 个；7 系列 tilegrid 有 CLB、IO、BRAM、DSP、CMT 等；UltraScale+ 再加上 CAR 与时钟。</figcaption>
</figure>

所以换器件只是换文件，Rust 类型不必为某个器件做特殊修改。这份知识被四个阶段共用：

<figure markdown>
  ![设备数据库被布局器、布线器、比特流生成器、时序分析器四处消费](../assets/figures/reticle/reticle-17-four-consumers.webp)
  <figcaption markdown="1">同一份器件知识，各取所需：布局器用 `BelRole` 判断 BEL 能否容纳该类逻辑（决定放在哪），布线器用 `PipDecl` 建资源图（决定怎么连），比特流生成器收集 `ConfigBit`（决定写哪些位），时序分析器按 `BelRole` 选延迟模型（决定每条弧多快）。</figcaption>
</figure>

器件知识的唯一来源是 `Arch`，四个阶段只读不改——这也是这套后端能把「器件支持」和「算法」解耦的原因。

### 约束文件：iCE40 的 PCF

PCF（physical constraints file）每行一条约束，语法简单到可以手写。下面是全书那个 `and_or` 的约束：

```text
# and_or.pcf —— 端口到物理引脚的映射
set_io clk 35
set_io a   36
set_io b   37
set_io c   38
set_io d   39
set_io q   40
```

引脚号**必须查你手上板卡的原理图**。上面这组数字只是本书示例板卡的取值，换一块板子几乎一定不同；引脚写错最常见的现象是“位流下载成功但完全没有反应”。频率约束不写在 PCF 里，而是通过 `nextpnr` 的 `--freq` 参数传入——这也是 FPGA 与 ASIC 的一个差异：ASIC 用 SDC 统一表达时钟，各 FPGA 厂商的约束语言各不相同。

### 四行命令跑通

先准备好两个源文件：`and_or.v`（全书共用的四行 RTL）和上面那个 `and_or.pcf`。然后在同一个目录里依次执行：

```bash
# 1) 综合：RTL → 门级网表，写成 nextpnr 能读的 JSON
yosys -p "synth_ice40 -top and_or -json and_or.json" and_or.v
# 期望：末尾打印 "Number of cells" 与若干 SB_LUT4 / SB_DFF；
#       目录里出现 and_or.json（几十 KB 的文本，可以直接用编辑器翻）

# 2) 布局布线：JSON + PCF → ASC（配置位的文本形式）
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25
# 期望：依次打印 Device utilisation、Placing ... cells、Routing ...，
#       最后一段是 "Max frequency for clock 'clk': ... MHz (PASS at 25.00 MHz)"

# 3) 打包：ASC → 二进制位流
icepack and_or.asc and_or.bin
# 期望：无输出即成功；and_or.bin 就是可以写进芯片的配置位流

# 4) 下载：把位流写进板子上的配置闪存（需要连着板子）
openFPGALoader -b ice40_generic and_or.bin
# 期望：打印检测到的 cable、IDCODE 与写入进度；
#       -b 指定板卡类型，不确定就先跑 openFPGALoader --detect 看连上了什么
```

三个参数值得单独解释：

- `--hx8k` 指定目标器件型号。nextpnr 需要知道具体型号，因为不同型号的 LUT 数量、BRAM 数量、时钟网络都不同；写法是型号小写，如 `--up5k`、`--lp8k`。
- `--package ct256` 指定封装。封装决定引脚编号的合法范围，所以 PCF 里的引脚号必须与封装匹配；不确定时可以省略，让工具按 JSON 里的端口自由分配（这时 PCF 里就不能写 `set_io`）。
- `--freq 25` 是**目标频率约束**（MHz），供时序驱动的布局与布线评分使用。它不是“设定芯片跑 25 MHz”，而是“请朝 25 MHz 优化，并在结束时告诉我达没达到”。

**没有板子也能走完前三步。** `icepack` 之后流程就结束了，`.asc` 与 `.bin` 都是可以留档的产物；只有第 4 步需要硬件。如果连 nextpnr 都跑不动（比如机器上没有装、或者只是想看综合结果），停在第 1 步也完全说得过去。

#### 位流里到底写什么

`.asc` 是文本、`.bin` 是打包后的二进制，两者携带的配置位完全一样。另一种容器形式把这件事讲得更清楚：位流生成本质上就是把「配置语义」翻译成「比特坐标」。

<figure markdown>
  ![Pip 开关与 LUT4 / DFF 需要置位的比特，ConfigBit 是 tile 位图中的一个格子](../assets/figures/reticle/reticle-18-configbit-coord.webp)
  <figcaption markdown="1">LUT4 与 DFF 只占选中原语时需要置位的那几位，常开连接干脆不需要配置位；`ConfigBit (row, col)` 最终只是 tile 位图里的一格。</figcaption>
</figure>

比特流模块只按坐标写位，不理解位的含义；语义全在架构数据库那边。

<figure markdown>
  ![ConfigEntry::Cell / Tied / PipDecl.bits 归一到 ConfigBit，以及 RTBS 文件格式](../assets/figures/reticle/reticle-19-configbit-to-bit.webp)
  <figcaption markdown="1">语义侧三种来源（`ConfigEntry::Cell`、`ConfigEntry::Tied`、`PipDecl.bits`）归一到 `ConfigBit (row, col)`，落进「行主序、每字节低位优先」的 tile 位图；右侧是 RTBS 布局：4 字节魔数、1 字节版本、device 字符串、tile 数量，每个 tile 再写坐标、keyword、位图行列与 `rows × cols / 8` 字节数据。</figcaption>
</figure>

<figure markdown>
  ![比特流生成：从 Placement 与 Pip 集合收集 ConfigBit，输出 .asc 与 RTBS](../assets/figures/reticle/reticle-20-bitstream.webp)
  <figcaption markdown="1">输入是 Placement（Cell → Site，如 `INIT`）和每条 Net 的 Pip 集合；收集阶段按 Arch 查表——`BelDecl.ConfigEntry` 给出该 BEL 上原语对应的位，`PipDecl.bits` 给出使用该 Pip 需置位的位，按 `bit_rows × bit_cols` 摆进位图。</figcaption>
</figure>

输出两种形式：IceStorm 风格的 `.asc` 文本，以及带 `magic: RTBS` 头的二进制容器（小端序、行主序、低位优先）。生成器不需要理解 LUT 或 Pip 的语义，只按 `ConfigEntry` 与 `Pip.bits` 写入——上面第 3 步的 `icepack` 做的正是同一件事，只是它面对的是已知的器件格式。

### 内部三阶段：pack、place、route

nextpnr 的日志是分阶段的，每一段对应上一章的一个概念：

| 阶段 | 做什么 | 日志里看什么 |
| --- | --- | --- |
| pack | 把 LUT、FF、进位链打包成器件原语（逻辑单元、IO 单元、BRAM） | `Packing ...` 系列行，最后给出 `Packed logic cells` 之类的条数 |
| place | 决定每个单元放在阵列的哪一格；模拟退火加时序驱动 | `Placing N cells`，随后是退火过程与合法性检查结果 |
| route | 在可编程互连上为每条 net 找一条通路 | `Routing ... arcs`、`Routing complete`，失败时会报未布通的 net 数 |

place 是全局优化问题：单元之间的连接越短，互连延迟越小。nextpnr 默认用模拟退火（simulated annealing），靠扰动—评估—接受/拒绝逐步降低代价函数，代价里同时含线长与时序。可以用 `--placer` 换算法，但不同架构插件支持的取值不同，以 `nextpnr-ice40 --help` 的输出为准。

route 更接近图搜索：把互连资源建成一张带容量的图，为每条 net 搜路径。iCE40 提供两套布线器，`--router router2` 用另一套算法，在拥塞高的设计上有时结果更好，但更慢。

<figure markdown>
  ![FPGA 流程](../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">跑完一次就可以把日志对回这张图：你看到的每一段 Info 就是图里的一个方框。</figcaption>
</figure>

打包这一步决定了后面布线有多难，值得多看两张图。

<figure markdown>
  ![打包密度：打包阶段的局部属性](../assets/figures/fpga-pack/fpga-pack-01-density.webp)
  <figcaption markdown="1">打包阶段的位置与输出、密度的定义，底注点出引脚瓶颈。

  - 打包在综合之后、布局之前：把 LUT、FF、进位链、MUX 这些细粒度单元塞进 SLICE、IO、EBR、DSP 等基本物理资源（BEL），输出是每个 BEL 里装了哪些逻辑单元；布局才决定每个单元的坐标。
  - 密度定义成 $\rho(R)=\text{已占用的 BEL 数}\div\text{区域 }R\text{ 的 BEL 总数}$，也可以按资源分别算 $\rho_{\text{LUT}}$、$\rho_{\text{FF}}$、$\rho_{\text{pin}}$。
  - 底注是本图的关键：$\rho_{\text{pin}}$ 往往比 $\rho_{\text{LUT}}$ 更早成为瓶颈——逻辑能塞得很满，可引出的物理引脚是有限的。
  </figcaption>
</figure>

<figure markdown>
  ![引脚瓶颈：为什么打包密度影响布线](../assets/figures/fpga-pack/fpga-pack-02-pin-bottleneck.webp)
  <figcaption markdown="1">以 ECP5 的一个 SLICE 为例（数字为示意），说明引脚密度如何变成拥塞热点。

  - 低密度打包 $\rho=0.25$ 时只有一个 LUT 用 F0 引出，其余引脚空闲，布线宽松。
  - 高密度打包 $\rho=1.0$ 时四个输出引脚全被占满，四根网线必须从同一个 SLICE 引出。
  - 于是 $\text{pin\_density}(R)=\text{从 }R\text{ 引出的网线数}\div\text{pin\_capacity}(R)$ 升高，大量网线从同一小区域涌出，demand/capacity 飙升，成为拥塞热点。
  </figcaption>
</figure>

两张图接着说明「密度不是越高越好」，以及同一个网表换一种打包会差多少。

<figure markdown>
  ![打包密度的两面性：太稀和太密都坏](../assets/figures/fpga-pack/fpga-pack-03-density-tradeoff.webp)
  <figcaption markdown="1">三档打包密度的对比，底部的打包目标同时约束面积、线长与拥塞。

  - 太低（$\rho\approx0.2$）时资源浪费、单元分散，网线变长、HPWL 增大、搜索空间变大，延时跟着上升。
  - 适中（$\rho\approx0.6-0.8$）时资源利用率与引脚压力平衡，线长合理、局部拥塞可控，布线协商轮次少、收敛平稳。
  - 太高（$\rho\approx1.0$）时引脚成为瓶颈，$over(n)$ 集中在少数区域，协商轮次与拆线重布都变多，时序恶化。
  - 底部的打包目标同时约束面积、线长与拥塞：$\min\ \lambda_{\text{area}}\cdot\text{used BEL}+\lambda_{\text{wire}}\cdot\text{HPWL}+\lambda_{\text{cong}}\cdot\sum\text{pin\_density}(R)$。
  </figcaption>
</figure>

<figure markdown>
  ![同一个网表，两种打包](../assets/figures/fpga-pack/fpga-pack-04-two-packings.webp)
  <figcaption markdown="1">4 个 LUT、每个输出都要送到 SLICE 外部：打包 A 把四个 LUT 塞进同一个 SLICE0，四个输出挤在 F0~F3 上，出 SLICE 的通道 demand=4、capacity=2、$over=2$，四根线被迫分散绕行；打包 B 分成两个 SLICE，每个只需引两根，demand=2、capacity=2、$over=0$。同样的 4 个 LUT、同样的网线，打包 B 的布线难度远低于 A。</figcaption>
</figure>

## 二、读懂输出

这一组只看两样东西：一份时序报告怎么读，一张布局图怎么读。

### 读时序报告

布完线，nextpnr 会打印每个时钟域的最差可达频率。输出形态大致如下（数值是示例值，随器件、版本、随机种子变化）：

```text
Info: Critical path report for clock 'clk' (posedge -> posedge):
Info: curr total
Info: 2.10  2.10  Source clk
Info: 0.35  2.45    Net clk_global (0,0) -> (5,3)
Info: 0.90  3.35    Net $nextpnr_nand2_... (3,4) -> (5,3)
Info: 0.80  4.15    Net $nextpnr_... (7,1) -> (5,3)
Info: 0.60  4.75  Setup and_or.q
Info: Max frequency for clock 'clk': 210.53 MHz (PASS at 25.00 MHz)
```

读法是两列：`curr` 是这一行的增量延迟，`total` 是累计到达时间。`Net` 行是可编程互连的延迟，`Setup` 行是触发器的建立时间，最后一行把总延迟换算成频率。

- 末行括号里的 `PASS at 25.00 MHz` 表示达到了 `--freq` 给的目标；如果显示 `FAIL at ...`，说明目标没达到。
- 默认情况下时序失败会让 nextpnr 以非零状态退出、不写位流。想“先出位流再慢慢优化”，加 `--timing-allow-fail`。
- 想看一份结构化的报告，用 `--report report.json`（JSON 格式，含各时钟域的 $f_{\max}$ 与关键路径），便于脚本处理。

### 看一眼布局

nextpnr 可以开图形界面（需要 X server，WSL2 下用 WSLg）：

```bash
# 带 GUI 重跑：可以看单元布局、拥塞热度与关键路径高亮
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --gui

# 不开窗口，直接导出 SVG：适合写文档或放进版本库
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --placed-svg placed.svg --routed-svg routed.svg
```

`--placed-svg` 只画布局，`--routed-svg` 连布线一起画。看这两张图的方法是：先看单元是否集中在少数几行（集中说明逻辑耦合紧、线短），再看拥塞着色是否出现深色区块（深色说明那片互连资源快用满了，布线器会绕远路或直接失败）。

## 三、和 ASIC 比

同样的四个阶段，两边的资源模型差在哪，以及这条差异如何决定谁更容易「不收敛」。

### 与 OpenROAD 对照

同样的四个阶段，两套工具用的是完全不同的算法与文件格式：

| 阶段 | nextpnr（FPGA） | OpenROAD（ASIC） | 约束语言 |
| --- | --- | --- | --- |
| 输入 | Yosys JSON 网表 | LEF + Liberty + 门级 Verilog 网表 | PCF / LPF / CST vs SDC |
| 布局 | 模拟退火 + 时序驱动代价 | 解析式布局（global placement）+ 合法化（detailed placement） | — |
| 时钟 | 专用全局时钟网络，工具自动分配 | 需要显式做时钟树综合（CTS） | — |
| 布线 | 互连图搜索，导线资源离散且固定 | 全局布线（global route）+ 详细布线（detailed route） | — |
| 输出 | `.asc` → `.bin` 配置位流 | DEF + GDSII 版图 | — |

最值得记住的差异是**时钟**：ASIC 的时钟树是设计出来的，FPGA 的时钟网络是预先造好的。所以 nextpnr 没有 CTS 阶段，也没有 `set_clock_uncertainty` 这类约束。

### 布局布线：谁做哪一部分

上一节对比的是「工具长什么样」。把镜头拉近到算法内部，会发现两边的骨架几乎重合，真正分叉的只有一件事：资源是从哪来的。

<figure markdown>
  ![布局布线的分工：共用骨架与两条分叉](../assets/figures/fig-pnr-split.svg)
  <figcaption markdown="1">上面一层是两边共用的求解骨架，下面分成两支：左边只有在已有资源里「选」的自由度，右边连资源本身都要在这一轮「造」出来。</figcaption>
</figure>

- 共用骨架是五件事：网表超图视图（cell / net / pin）、加权线长目标（HPWL 或它的二次型松弛）、A\* 加 history cost 的拥塞协商布线、独立的合法化阶段，以及把 slack 折进权重的时序驱动。
- 时序权重的最简形式是 $W(e)=1+\alpha\sum_{p\ni e}c_p^2$，其中 $c_p$ 是归一化到 $[0,1]$ 的 criticality（nextpnr 里叫 `getCriticalities()`），$\alpha$ 取 10 量级。用平方而不是线性，是为了让接近违例的路径拿到压倒性的权重，同时不把全部路径一起抬高。
- FPGA 侧是三个「没有」：没有 sizing、没有 buffer 插入（网表里已有的缓冲器不算，路由器不新造）、没有 CTS；连 DRC 都退化成一条——一根 wire 只能给一个 net。
- 这条退化也是 nextpnr 那几条布线不变量的来源：资源固定且容量为 1，路由器就必须能从「谁占了我想要的 wire」反查出该拆谁，所以架构插件要实现 `getConflictingWireWire()` 这类接口。
- ASIC 侧是三个「可以」：可以换驱动强度、可以插缓冲、可以加金属层，时钟树由 CTS 现场生成。可行域不是给定的，而是工具撑开的——这也是 ASIC 迭代按小时到天计的原因。

把两边摊开成表，共用与专属就一目了然：

| 维度 | 共用（算法同源） | FPGA 专属 | ASIC 专属 |
| --- | --- | --- | --- |
| 单元视图 | cell / net / pin 组成的超图 | 单元是器件原语：LUT、FF、BRAM、DSP | 单元是标准单元与 macro，种类以百千计 |
| 布局目标 | 加权线长加时序权重 | 分配到固定 Bel，是 assignment 问题 | 连续坐标加 row/site 对齐，可同时做 sizing |
| 合法性 | 独立的 legalization 阶段 | `isBelLocationValid()`：离散、有限、架构自定义 | 行内对齐、macro 间距、密度网格 |
| 布线 | A\* 加 history cost 反复 rip-up | 在预置的 wire / pip 图上选路，容量恒为 1 | 全局布线加详细布线，逐层画金属，容量按 track 数 |
| 时钟 | 都要参与时序分析 | 走预置全局网络，skew 由架构给定 | 由 CTS 现场生成，可用 useful skew |
| 物理验证 | 都要求结果可制造 | 隐含在「容量为 1」里 | 独立的 DRC / LVS 引擎 |
| 迭代成本 | — | 分钟级，敢反复重跑 | 小时到天级，试错要算钱 |

!!! note "参考项目：RustEDA 的 RustROAD，把「ASIC 三个可以」逐条走了一遍"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) 的物理实现模块 RustROAD 是纯 Rust 的开源 ASIC 后端，正好可以对着上表右列看：宏布局用确定性模拟退火，代价是 $C=\mathrm{HPWL}+w_1\cdot\mathrm{halo}+w_2\cdot\mathrm{overlap}$——和 nextpnr 的 placer 同源；标准单元的全局布局换成 ePlace，把「密度均匀」写成静电场 $\min_q W(q)+\lambda\int(\rho-\rho_{\text{target}})^2$，再合法化到行与槽位；CTS 插时钟缓冲树；resize 与 STA 组成违例驱动的闭环，每轮 upsize、插 buffer、改扇出，局部合法化在微秒级，DRV 清零才交给布线；布线违例拆线重布，另有一个天线外环按 $AR=A_{\text{metal}}/A_{\text{gate}}\le CAR$ 插二极管或跳层。
    值得盯着看的是这些闭环的退出条件——全都是「清零」，不是「跑够 N 轮」。这正是本章「读时序报告」一节里那个 `--timing-allow-fail` 的镜像：FPGA 允许时序不过也先把位流吐出来，ASIC 的闭环不把 DRV 清干净就不往下走。它的文档同时标了边界：全片 detailed routing 尚未签核认证，现阶段是「块内全签核、顶层抽象装配」——所谓「工具能撑开可行域」，撑到哪一层要写清楚。

所以 nextpnr 的 `bindBel` / `bindWire` / `bindPip` 三个动作有共同点：占用的都是**已经存在**的资源。ASIC 工具里没有对应的「占用」，只有「新建」——**FPGA 在造好的迷宫里选路，ASIC 一边选路一边铺迷宫。**

## 四、资源与时钟

这一组回到器件本身：这个电路占多少资源、时钟资源怎么插缓冲、时钟树与 MMCM 在工具里怎么搭。

### 这个电路占多少资源

iCE40 HX8K 有 7680 个逻辑单元、32 块 4 kbit BRAM，以及若干 PLL。本书这个 `and_or` 综合后只有两三个 LUT4 加一个触发器，利用率分母是 7680，所以日志里会显示接近 0%。

!!! tip "为什么它几乎不占资源"
    四行 RTL 只描述了一个 5 输入组合函数加一个触发器。5 个输入装不进一个 LUT4，所以至少要两级 LUT，但也就到此为止了；全器件 7680 个逻辑单元意味着这块芯片能装下数千个这样的模块。想知道“真的塞满”是什么样子，可以拿一个 RISC-V 软核的综合报告（比如 picorv32）对照着看资源表和时序报告。

### 时钟资源与自动插缓冲

上面说 FPGA 的时钟网络是预先造好的。这一节看它由哪些原语搭成，以及 nextpnr 在什么时候替你插缓冲——这些原语都是器件里已有的固有资源，工具只做「选择与放置」，不做「创造」。

<figure markdown>
  ![FPGA 缓冲器原语：BUFG / BUFR / BUFCE / IOB](../assets/figures/fpga-clock/fpga-clock-01-primitives.webp)
  <figcaption markdown="1">四种原语的区别在覆盖范围与使能方式：BUFG 是全局时钟缓冲器，驱动整个器件、路径对称、偏斜最小，但数量有限；BUFR 只覆盖所在 Bank 或相邻区域，比 BUFG 省资源；BUFCE 在缓冲器上加了使能端，可动态开关时钟、让下级触发器停止翻转；IOB 位于引脚边界，把内部逻辑接到器件引脚。</figcaption>
</figure>

有了 BUFCE 这类原语，FPGA 上的「门控」就不该拿查找表搭：用 LUT 与门切时钟会引入不可预测的延迟与毛刺，还会把一条时钟变成大量局部时钟网络。

<figure markdown>
  ![在 FPGA 上怎么实现门控](../assets/figures/fpga-clock/fpga-clock-02-gating-on-fpga.webp)
  <figcaption markdown="1">左边是不推荐的做法——用 LUT 做与门切时钟；右边是推荐做法——把 CE 接进 BUFGCE，再由它驱动下游触发器。中间三步是工具链的分工：综合阶段识别互斥的使能逻辑并插入时钟使能，布局布线阶段把 BUFGCE 放到全局时钟网络上，静态时序分析把 CE 端口当作时钟路径的一部分检查。检查项：使能信号必须满足建立保持要求，同一时钟域尽量共用一个门控点，不要用普通信号驱动多个门控单元形成时钟树。</figcaption>
</figure>

缓冲不只出现在时钟上。布线阶段 nextpnr 会自己插：

<figure markdown>
  ![nextpnr 中的自动缓冲器插入](../assets/figures/fpga-clock/fpga-clock-03-auto-buffer-loop.webp)
  <figcaption markdown="1">时序驱动的布局布线主循环：布局 → 布线 → 时序分析引擎评估建立/保持；达标则布线完成，未达标就进入自动缓冲器插入——识别关键路径，在长线或高扇出节点插入缓冲器，重新评估时序后进入下一轮。右下角标注的 `--tmg-ripup` 会在需要时拆线重布，再次优化。</figcaption>
</figure>

<figure markdown>
  !["自动"体现在哪些环节](../assets/figures/fpga-clock/fpga-clock-04-automation-stages.webp)
  <figcaption markdown="1">三处自动行为：打包阶段为顶层端口自动插入 I/O 缓冲器（可用 `--no-iobs` 或 `--out-of-context` 绕过）；布线阶段发现长距离走线或高扇出网络的延迟超标时，自动插入多级缓冲器；时钟处理阶段把时钟信号自动提升为 BUFG/BUFR，并为其安排布局。三个环节都不需要用户手工例化缓冲器。</figcaption>
</figure>

<figure markdown>
  ![自动插入与架构原语](../assets/figures/fpga-clock/fpga-clock-05-select-not-create.webp)
  <figcaption markdown="1">工具做的是从架构已有的原语库里挑一个（BUFG、BUFHCE、BUFCE、IOB、BUFR 都是固有资源），按它的驱动范围放到物理上合适的位置，而不是在任意逻辑路径上随意添加通用缓冲器。</figcaption>
</figure>

所以读日志时不必去找「谁插了这个 buffer」：`--freq` 不达标之后冒出来的那些缓冲器是工具自己加的。想干预通常改约束或换器件，手工例化原语只留给特殊目的。

### 时钟树在工具里怎么搭

时钟不是普通网线，工具对它是单独一趟流水线。

<figure markdown>
  ![时钟树总体流程](../assets/figures/fpga-clock/fpga-clock-10-clock-pipeline.webp)
  <figcaption markdown="1">五个步骤串起来：先做扇出分析，再按阈值决定插不插缓冲器（下一张图展开），然后做资源检查（$\text{used\_bufg}<\text{available\_bufg}$），通过后由布线器把这些缓冲器引导到全局时钟网络（`RouteOptions::network=GlobalClock`），最后 STA 以 propagated 模式计算真实时钟延迟，而不是假设时钟瞬时到达。</figcaption>
</figure>

<figure markdown>
  ![扇出分析：按时钟引脚计数](../assets/figures/fpga-clock/fpga-clock-11-fanout-analysis.webp)
  <figcaption markdown="1">扇出不能按「连了几根网线」算，要按「接了几个时钟引脚」算：一个 8 位寄存器的时钟端贡献 8 个扇出，$\text{fanout}=1+8+1=10$。下面的表给出判定——`clk_a` 扇出 10，插；`clk_b` 扇出 3，不插；`clk_mmcm` 扇出只有 1，但目标是 MMCM 输入，仍然插（强制）。</figcaption>
</figure>

<figure markdown>
  ![全局缓冲器资源约束检查](../assets/figures/fpga-clock/fpga-clock-12-bufg-resource-check.webp)
  <figcaption markdown="1">决定要插之后还要看资源够不够：$\text{available\_bufg}=32$、$\text{used\_bufg}=4$ 时通过；想要第 33 个就越界，工具报 `NO_GLOBAL_BUFFER` 并给出警告。注意它不会悄悄退回普通 fabric 布线——那等于把全局时钟降级成本地网络，偏斜与时序都会失控；出路只有减少时钟域或换更大的器件。</figcaption>
</figure>

### MMCM 与时钟域

时钟还可能是 MMCM/PLL 产生的，这时路径比普通时钟多几段。

<figure markdown>
  ![MMCM/PLL 时钟路径全景](../assets/figures/fpga-clock/fpga-clock-13-mmcm-path.webp)
  <figcaption markdown="1">输入侧：`clk_in` 先过 BUFG 再进 CLKIN；输出侧：CLKOUT0 与 CLKOUT1 各自过 BUFG 再上全局网络；反馈侧：CLKFBOUT 回到 CLKFBIN 的这段不插 BUFG，保持直连——反馈路径是用来对齐相位的，插缓冲器只会把相位估错。下面的表把三条路径与「插什么」逐行对应。</figcaption>
</figure>

<figure markdown>
  ![相关时钟与无关时钟](../assets/figures/fpga-clock/fpga-clock-14-related-clocks.webp)
  <figcaption markdown="1">同一个 MMCM 的两个输出（例如 83.33 MHz 与 166.67 MHz）频率不同但相位固定，属于相关时钟，跨域路径要按 setup/hold 正常检查；不同 MMCM 的输出之间没有固定相位关系，属于无关时钟，工具不能也不该按统一时钟去算，只能交给 CDC 单独检查。</figcaption>
</figure>

## 下一步

流程跑通了，但你可能还没装齐工具。下一篇 [5.1 环境搭建](../labs/15-setup.md) 把 Yosys、nextpnr、OpenROAD、KLayout 一次装好，并给出一个自检脚本，让你确认自己机器上的版本与本书一致。

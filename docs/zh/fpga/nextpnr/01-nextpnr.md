---
title: "nextpnr：定位与第一次跑通"
description: "nextpnr 在开源 FPGA 流程里的位置、arch 插件里装的到底是什么、PCF 引脚约束怎么写，以及从 Yosys JSON 到 .asc 的四行命令与各自的期望输出。"
---

# nextpnr：定位与第一次跑通

上一章讲了 FPGA 内部的 LUT 与互连；这一章把它们跑起来。工具是 nextpnr：它接收 Yosys 写出的 JSON 网表，输出一个描述配置位的 `.asc` 文件。中间三个阶段的日志，正是上一章那些结构在真实工具里的样子。

这一页走完从网表到配置位流：工具定位、约束文件、四行命令，以及中间那三个阶段的内部结构。

## nextpnr 的定位

nextpnr 是 YosysHQ 维护的通用 FPGA 布局布线器（place & route）。“通用”体现在它的架构（arch）插件机制：同一套核心代码，配不同插件就能处理不同厂商的器件。它取代了早期的 arachne-pnr，目前仍在活跃开发。

| 架构插件 | 命令 | 器件族 | 约束文件格式 |
| --- | --- | --- | --- |
| iCE40 | `nextpnr-ice40` | Lattice iCE40（LP/HX/UP 系列） | `.pcf`（physical constraints file） |
| ECP5 | `nextpnr-ecp5` | Lattice ECP5 | `.lpf`（Lattice preference file） |
| Nexus | `nextpnr-nexus` | Lattice Nexus（Certus-Nexus） | `.pdc` |
| Gowin | `nextpnr-himbaechel` | Gowin GW1N/GW2A 等 | `.cst`，通过 `--vopt cst=<file>` 传入 |
| Generic | `nextpnr-generic` | 自定义/教学用架构 | 由架构插件自行约定 |

!!! note "输入只有两样东西"
    一是 Yosys `write_json` 出来的 JSON 网表（有哪些单元、怎么连），二是约束文件（哪个端口绑到哪个物理引脚、时钟频率多少）。没有版图，没有 LEF（library exchange format，单元的物理抽象）、没有 Liberty（单元时序与功耗库）——FPGA 的资源是固定的，不需要“选单元”。

### 同一份网表，两条出路

把工具链换个组织方式，架构插件这一步可以提前：综合完先决定由谁收尾。reticle 的 `synthesize_for` 就是这样分叉的。

<figure markdown>
  ![reticle FPGA 后端流程图：综合、导出与自研后端两条路径](../../assets/figures/reticle/reticle-01-backend-flow.webp)
  <figcaption markdown="1">综合之后分成 out 与 through 两条路。</figcaption>
</figure>

- `synthesize_for` 把 IR 展平、综合、映射到 LUT，再清理重命名，输出器件原语网表。
- out 路径：`export_nextpnr()` / `export_vendor()` 把网表交给 nextpnr 或 Vivado（AMD/Xilinx 的 FPGA 开发套件）。
- through 路径：Arch 指导的 `place_and_route()`，在同一个工具里跑完布局布线。

两条路径共用同一份器件原语网表，区别只在谁来收尾：through 路径还要 `place::place()`、`route::route()`、`bitstream::generate()` 三步。本章走的是 out 路径——nextpnr 接手网表。

### 一个 arch 插件里装的是什么

「arch 插件」听起来抽象，落到实处就是一份器件数据库：每种原语、每根 wire、每个开关，以及它们对应的比特位置。上面那种实现把它写成 `.arch` 文本，解析进内存。

<figure markdown>
  ![`device.rs` 中的 Arch、TileType、BelRole、BramModeLayout、WireDecl/PipDecl](../../assets/figures/reticle/reticle-05-device-rs-types.webp)
  <figcaption markdown="1">`Arch` 持 `parts`、`grid</figcaption>
</figure>

- (width, height)`、`tile_types: Vec<TileType>`；`TileType` 的 `bit_rows / bit_cols` 决定该 tile 位图大小；`BelRole` 用枚举为 BEL 赋语义角色（Lut、Mmcm、Bscan、Icap 等）。

<figure markdown>
  ![`.arch` 关键字与内存类型的对应表](../../assets/figures/reticle/reticle-06-arch-decl-to-type.webp)
  <figcaption markdown="1">每个 `.arch` 关键字都落到一个内存类型</figcaption>
</figure>

- `device / arch` → `Arch`，`tile` → `TileType`，`wire` → `WireDecl`，`bel` → `BelDecl`（含 kind 与 role），`pip` → `PipDecl`，`config` / `tied` → `ConfigEntry`。

<figure markdown>
  ![Arch 与 TileType 的字段结构](../../assets/figures/reticle/reticle-07-arch-tiletype-blueprint.webp)
  <figcaption markdown="1">`.arch` 刻意扁平：成员之间用显式的 tile type 名称互相引用。</figcaption>
</figure>

- `TileType` 下是三类成员 `wires` / `bels` / `pips`，wire 的 `span` 还能跨 tile 延伸，如 `span 4 0` 向列方向延伸 4 个 tile。

<figure markdown>
  ![三种架构描述对应的 tile type 数量](../../assets/figures/reticle/reticle-12-tiletype-count.webp)
  <figcaption markdown="1">`tile_types.len()` 只由声明条目数决定。</figcaption>
</figure>

- 合成测试架构只有 1 个；7 系列 tilegrid 有 CLB、IO、BRAM、DSP、CMT 等。
- UltraScale+（Xilinx 的高端器件系列）在 7 系列基础上再加 CAR 与时钟 tile。

所以换器件只是换文件，Rust 类型不必为某个器件做特殊修改。这份知识被四个阶段共用：

<figure markdown>
  ![设备数据库被布局器、布线器、比特流生成器、时序分析器四处消费](../../assets/figures/reticle/reticle-17-four-consumers.webp)
  <figcaption markdown="1">同一份器件知识，四个消费者各取所需。</figcaption>
</figure>

- 布局器用 `BelRole` 判断 BEL 能否容纳该类逻辑——决定放在哪。
- 布线器用 `PipDecl` 建资源图——决定怎么连。
- 比特流生成器收集 `ConfigBit`——决定写哪些位。
- 时序分析器按 `BelRole` 选延迟模型——决定每条弧多快。

器件知识的唯一来源是 `Arch`，四个阶段只读不改——这也是这套后端能把「器件支持」和「算法」解耦的原因。

### 核心与插件之间的契约

「解耦」在 nextpnr 里是一条 C++ 继承链加一组纯虚函数：核心只按 `ArchAPI` 调用，插件负责实现；换器件改的是实现，不是核心。

<figure markdown>
  ![ArchAPI：核心只认契约，各家架构自行实现](../../assets/figures/nextpnr/nextpnr-01-archapi-contract.webp)
  <figcaption markdown="1">左侧核心只认 `ArchAPI` 这组纯虚接口，右侧三家架构各自实现后注册回核心。</figcaption>
</figure>

- 核心侧：`BaseCtx` 装 cells / nets 两张表，Pack、Placer、Router 都通过 `ArchAPI` 问「这个 BEL 叫什么、这条 Pip 能不能用、pack / place / route 怎么做」。
- 契约侧：`getBelByName()`、`getPipByName()`、`checkBelAvail()`、`checkPipAvail()` 加 pack / place / route 三个入口；`BaseArch` 给出默认实现，可选继承。
- 插件侧：ICE40（`IceArch` / `IceBel` / `IcePip`）、ECP5（`Ecp5Arch` / `Ecp5Bel`）、UltraScale+（`UltraScaleArch` / `BelBucket`），各自再实现一遍 pack / place / route。
- 两侧用 `IdString` 这种轻量 ID 对齐名字；新增一款 FPGA 只要实现这组接口，核心代码不改。

再往下一层看，核心的数据结构本身也是分层继承的：网表容器在最底，架构特化在中间，最终类型在最上。

<figure markdown>
  ![继承链与 ArchAPI 的双重契约](../../assets/figures/nextpnr/nextpnr-02-inheritance.webp)
  <figcaption markdown="1">`BaseCtx → Arch → Context` 是继承链，`ArchAPI → BaseArch` 是旁挂的纯虚契约。</figcaption>
</figure>

- `BaseCtx` 只管网表：`cells: map<IdString, unique_ptr<CellInfo>>` 与 `nets: map<IdString, unique_ptr<NetInfo>>`。
- `Arch<ArchRanges>` 在它上面加 `pack()` / `place()` / `route()` 与四个合法性检查，是架构特化层；`Context` 是最终类型，也是工具主流程拿到的入口。
- `ArchAPI` 是纯虚接口，`BaseArch` 提供默认实现：架构插件可以自己实现契约，也可以继承默认实现，两条路都合法。
- 网表侧 `CellInfo` / `NetInfo`（`ports` 用 `PortRef` 指回器件端口）与器件侧 `Bel` / `Pip` / `Wire` 都挂在 `Context` 上，换个器件只换后者。

## 约束文件：iCE40 的 PCF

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

## 四行命令跑通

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

- `--hx8k` 指定目标器件型号。nextpnr 需要知道具体型号，因为不同型号的 LUT 数量、BRAM 数量、时钟网络都不同；写法是型号小写，如 `--up5k`（UltraPlus 5K，同属 iCE40 的小容量低功耗型号）、`--lp8k`。
- `--package ct256` 指定封装。封装决定引脚编号的合法范围，所以 PCF 里的引脚号必须与封装匹配；不确定时可以省略，让工具按 JSON 里的端口自由分配（这时 PCF 里就不能写 `set_io`）。
- `--freq 25` 是**目标频率约束**（MHz），供时序驱动的布局与布线评分使用。它不是“设定芯片跑 25 MHz”，而是“请朝 25 MHz 优化，并在结束时告诉我达没达到”。

**没有板子也能走完前三步。** `icepack`（把文本 `.asc` 打包成二进制 `.bin` 的小工具）之后流程就结束了，`.asc` 与 `.bin` 都是可以留档的产物；只有第 4 步需要硬件。如果连 nextpnr 都跑不动（比如机器上没有装、或者只是想看综合结果），停在第 1 步也完全说得过去。

## 下一步

命令跑通了，但位流里到底写了什么、工具内部三阶段各做什么，见 [4.2.2 位流与内部三阶段](02-bitstream.md)。

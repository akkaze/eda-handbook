---
title: "器件、LUT 与位流"
description: "一块 FPGA 里到底有什么：可配置逻辑块与连线网、一个 tile 的构成、查找表如何装下任意组合函数、bitstream 是什么，以及它和 ASIC 的结构性差异。"
---

# 器件、LUT 与位流

前三部分的终点是一块 GDSII：几何固定下来，出厂之后电路就再也改不动。这一章换一条后端。同样的 RTL，不再综合成标准单元，而是综合成查找表与触发器；布线信息不写进金属，而是写进配置存储器——于是同一个芯片出厂后还能改。先把 FPGA 内部看清楚，再谈什么时候该选它。

<figure markdown>
  ![开源 EDA 工具地图](../../assets/figures/fig-tools.svg)
  <figcaption markdown="1">注意最右边那组：FPGA 路径与 ASIC 前端共用 Yosys，只是后端换成了 nextpnr 与位流工具。</figcaption>
</figure>

## 一块 FPGA 里到底有什么

FPGA（field-programmable gate array，现场可编程门阵列）的结构可以用一句话概括：**一堆可配置的逻辑块，加一张可配置的连线网**。逻辑块决定“算什么”，连线网决定“谁连谁”。两者的行为都由配置位（configuration bits）决定，而配置位来自一个文件。

| 资源 | 典型形态 | 在电路里扮演什么 |
| --- | --- | --- |
| 查找表（lookup table，LUT） | 4 输入或 6 输入，本质是一小块 SRAM | 任意组合函数，替代与或非门 |
| 触发器（flip-flop，FF） | D 触发器，通常紧邻 LUT | 时序单元，构成寄存器 |
| 进位链（carry chain） | 块与块之间的专用快速进位通路 | 加法器、计数器、比较器的加速器 |
| 块 RAM（block RAM，BRAM） | 每块几 kbit 的双端口 SRAM | 缓冲、FIFO（first-in first-out，先进先出队列）、大查找表 |
| DSP 块（digital signal processing block） | 乘法器 + 累加器 | 滤波、矩阵运算 |
| IO 块（I/O block） | 支持多种电平标准的双向引脚 | 与板卡和外部器件接口 |
| 可配置互连（configurable interconnect） | 分段导线 + 开关盒（switch box） | 把上面这些资源按需要连起来 |

LUT 和 FF 在物理上通常被做成一对，称为**逻辑单元（logic cell，LC）**：一个 4 输入 LUT 后面挂一个可选的 D 触发器。以 iCE40（Lattice 的低功耗 FPGA 系列）HX8K 为例，7680 个这样的逻辑单元、32 块 BRAM、外加若干 PLL（phase-locked loop，锁相环：把时钟倍频或分频），就构成了整个器件。数字以器件手册为准，不同封装只影响引脚数。

真正让 FPGA 与 ASIC 分道扬镳的是**互连**。ASIC 的连线是固定的金属；FPGA 的每个交叉点上都有一组传输门或 SRAM 单元，配置位为 1 就导通、为 0 就断开。所谓“给 FPGA 下载程序”，本质上就是把一张配置表写进这几十万到几百万个开关里。

### 一个 tile 里有什么

FPGA 的版图不是一整块，而是被切成规则的矩形，每个矩形叫一个 **tile**。tile 里放什么由它的类型决定：CLB（configurable logic block，可配置逻辑块）、IO、BRAM、DSP 各自是不同"房间"。reticle 把这个层次归纳成四个名词：BEL（basic logic element，基本逻辑单元：tile 内能放一个原语的槽位）、Tile（容器）、Pip（programmable interconnect point，可编程互连点）、RTBS（比特流容器）。

<figure markdown>
  ![BEL、Tile、Pip、RTBS 四个名词](../../assets/figures/reticle/reticle-03-four-nouns.webp)
  <figcaption markdown="1">BEL 声明在每个同类型 tile 上实例化为一个 site（如 X3Y5/lc0_lut）；Pip 是 src wire → dst wire 的有向连接，bits 为空表示常开。</figcaption>
</figure>

四个名词之间是包含与并列关系，摊开画是这样：

<figure markdown>
  ![Device → Tile → BEL / Wire / Pip 的包含关系](../../assets/figures/reticle/reticle-13-tile-container.webp)
  <figcaption markdown="1">BEL（查找表与触发器）和 Pip（可编程开关）都属于 Tile，二者并列、互不包含，中间靠 Wire（路由线）发生联系。</figcaption>
</figure>

这一层包含关系决定了后端所有"位置"的粒度：布局把 Cell 放到 Tile 里的 BEL site，布线在 Tile 之间的 Pip 上连线。

把上面四个名词画成电路，就是下面这样：

<figure markdown>
  ![一个 CLB tile 的内部：LUT4、DFF、PIP 与轨道](../../assets/figures/fig-tile-schematic.svg)
  <figcaption markdown="1">一次信号穿过 tile 的完整路径。</figcaption>
</figure>

- track_A 进 tile 后先经过一个 PIP（蓝色小方块，可编程开关），再接 LUT4 的输入。
- LUT4 的输出经内部 wire <code>n</code> 进 DFF（D flip-flop，D 触发器），DFF 的 q 再经第二个 PIP 回到 track_Y。

- track_B/C/D 直接进 LUT 的另外三个输入，clk 走专用网络。
- LUT 和 DFF 合起来是一个 BEL；两个 PIP 决定这个 tile 的布线可能性，它们的状态就是你的比特流里那几位。

这四层的分工正好对应后面每一步在改什么：综合决定 BEL 里填什么逻辑，布局决定 BEL 放进哪个 tile 的哪个位置，布线决定 Pip 的通断，生成比特流只是把结果翻译成配置位。

同一个 tile 类型只声明一次，网格里有多少个同类型 tile 就实例化多少份：

<figure markdown>
  ![多个 tile 实例共享同一个 TileType 声明](../../assets/figures/reticle/reticle-14-tiletype-reuse.webp)
  <figcaption markdown="1">tile type 的数量由架构文件决定，不由网格大小决定：14×18 的网格只需要 3 个声明，而不是 252 个拷贝。</figcaption>
</figure>

- 每个 tile 实例由 tile type 加坐标确定，例如 `X3Y5/lc0_lut`。

`TileType` 的字段就是蓝图本身：`name`、`keyword`、`bit_rows / bit_cols`、`wires`、`bels`、`pips`。

### 从 tile 到图

布线器并不直接看 tile。它沿着 BEL 引脚 → Wire → Pip → BEL 的引用链找路，得到一张**资源图**（routing graph），然后在这张图上搜索。

<figure markdown>
  ![BEL 引脚、Wire、Pip 之间的引用链](../../assets/figures/reticle/reticle-15-bel-and-pip.webp)
  <figcaption markdown="1">BEL 引脚之间没有直接边：中间隔着 Wire 与 Pip。所谓"容量"限制在 Wire 上，"能不能走"限制在 Pip 上。</figcaption>
</figure>

这也解释了 4.3 里那些数字的来源：容量（cap）是一条边能并行走几根线，FPGA 里通常就是 1；超容（over）就是 usage − cap。

把这条引用链一路画到比特位，起点是架构声明，终点是一个坐标：

<figure markdown>
  ![Arch → TileType → wires / bels / pips → ConfigBit 的引用关系图](../../assets/figures/reticle/reticle-16-reference-chain.webp)
  <figcaption markdown="1">一条引用链贯穿语义与比特位</figcaption>
</figure>

- `bels` 的 `pins` 指向 `WireRef`，`config` 是 `Vec<ConfigEntry>`（`Cell(primitive, bits)` 或 `Tied(pin, value, bits)`）
- `pips` 的 `bits: Vec<ConfigBit>` 与它们汇到同一个原子。

`ConfigBit` 是贯穿 BEL 配置与 Pip 配置的统一原子，位流生成不过是往这些坐标上写位。

## 为什么一张查找表能装下任意组合函数

$n$ 个输入的布尔函数一共有 $2^{2^n}$ 个：输入有 $2^n$ 种组合，每种组合的输出可以取 0 或 1，因此共有 $2^{2^n}$ 种真值表。$n = 4$ 时：

$$
2^{2^{4}} = 2^{16} = 65536
$$

也就是说，一个 4 输入组合逻辑的全部可能性只有六万多种，而**一张 16 bit 的 SRAM 就能存下其中任意一种**：把 16 个输出位按真值表顺序写进 SRAM，把 4 个输入接到 SRAM 的 4 根地址线上，读出的那一位就是函数值。

$$
\text{LUT}_n:\ \{0,1\}^{n} \to \{0,1\}, \qquad \text{存储量} = 2^{n}\ \text{bit}
$$

这解释了两件事。第一，为什么 LUT 的输入数 $n$ 是器件的关键指标：$n$ 越大，一级能吸收的逻辑越多，跨级互连越少，速度越快；但存储量按 $2^{n}$ 指数增长，$n = 6$ 时一个 LUT 就是 64 bit SRAM。第二，为什么 FPGA 综合器不关心你用 `&` 还是 `|` 写的——反正最后都变成填表。

## bitstream 到底是什么

布局布线的输出不是版图，而是一个**位流文件（bitstream）**：它按器件的固定格式逐位描述“每个 LUT 的 SRAM 填什么、每个开关盒哪几个开关导通、每个 IO 用哪种电平标准”。

- `.asc` 是文本形式，一行对应一组配置位，人可以读；
- `.bin` / `.bit` 是打包后的二进制，工具直接写进芯片。

开源流程能跑通 FPGA，前提是知道这个格式。iCE40 系列之所以是开源工具链里最成熟的目标，正是因为 Project IceStorm 项目用大量实验把它的比特流逆向清楚，并以数据库形式公开；ECP5（Lattice 的中端 FPGA 系列）对应的项目叫 Project Trellis。没有这份逆向工作，Yosys（开源 HDL 综合器）与 nextpnr（开源 FPGA 布局布线器）再准也算不出该往哪个位上写 1。

!!! note "为什么 FPGA 的开源比 ASIC 更难"
    ASIC 的中间格式（网表、DEF（design exchange format，布局布线的物理数据库）、GDS（版图几何））都有公开标准，各家工具能互读。FPGA 的比特流格式是厂商私有的二进制约定，没有文档。所以开源 FPGA 流程的第一步不是写算法，而是“猜格式”——这也是为什么开源支持集中在少数几个被逆向干净的器件族上。

## ASIC 与 FPGA 的对比

| 维度 | ASIC | FPGA |
| --- | --- | --- |
| 一次性工程费用（NRE，non-recurring engineering） | 高：掩模、IP、团队，先进工艺可达千万美元级 | 低：买芯片即可，开发成本主要是人力 |
| 单位成本 | 量大时极低，随产量摊薄 | 每颗固定，且高于同代 ASIC 裸片 |
| 最高频率 | 高，逻辑按需定制，没有多余负载 | 低，信号要穿过 LUT 与可编程互连 |
| 功耗 | 低，只为实际用到的逻辑供能 | 高，配置电路与互连带来额外静态与动态功耗 |
| 迭代时间 | 数月：改一版就要重做掩模 | 分钟到小时：重新综合、重新下载 |
| 可重构性 | 出厂后不可改 | 可现场升级，甚至运行中重配置 |
| 典型场景 | 大批量消费电子、手机 SoC、矿机 | 原型验证、小批量设备、需要现场升级的场合 |

一句话总结成本模型：设 ASIC 的 NRE 为 $C_{\text{NRE}}$、单片成本为 $c_{\text{asic}}$、FPGA 单片成本为 $c_{\text{fpga}}$，则产量 $N$ 的分界点是

$$
N^{*} = \frac{C_{\text{NRE}}}{c_{\text{fpga}} - c_{\text{asic}}}
$$

产量低于 $N^{*}$ 选 FPGA，高于它选 ASIC。工程上还要再叠加功耗、体积、频率与上市时间的权衡，但这个式子解释了为什么“样机用 FPGA、量产换 ASIC”是常见路线。

## 下一步

器件看清楚了，接着把 RTL 走成 LUT，并判断什么时候该选 FPGA，见 [4.1.2 从 RTL 到 LUT：时序与选型](02-mapping.md)。

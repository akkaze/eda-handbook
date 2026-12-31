---
title: FPGA 与 ASIC
description: 讲清查找表、触发器与可配置互连如何组成 FPGA，再用一张表对比 ASIC 在成本、频率与迭代速度上的取舍。
---

# FPGA 与 ASIC

前三部分的终点是一块 GDSII：几何固定下来，出厂之后电路就再也改不动。这一章换一条后端。同样的 RTL，不再综合成标准单元，而是综合成查找表与触发器；布线信息不写进金属，而是写进配置存储器——于是同一个芯片出厂后还能改。先把 FPGA 内部看清楚，再谈什么时候该选它。

<figure markdown>
  ![开源 EDA 工具地图](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">注意最右边那组：FPGA 路径与 ASIC 前端共用 Yosys，只是后端换成了 nextpnr 与位流工具。</figcaption>
</figure>

## 一、一块 FPGA 里到底有什么

FPGA（field-programmable gate array，现场可编程门阵列）的结构可以用一句话概括：**一堆可配置的逻辑块，加一张可配置的连线网**。逻辑块决定“算什么”，连线网决定“谁连谁”。两者的行为都由配置位（configuration bits）决定，而配置位来自一个文件。

| 资源 | 典型形态 | 在电路里扮演什么 |
| --- | --- | --- |
| 查找表（lookup table，LUT） | 4 输入或 6 输入，本质是一小块 SRAM | 任意组合函数，替代与或非门 |
| 触发器（flip-flop，FF） | D 触发器，通常紧邻 LUT | 时序单元，构成寄存器 |
| 进位链（carry chain） | 块与块之间的专用快速进位通路 | 加法器、计数器、比较器的加速器 |
| 块 RAM（block RAM，BRAM） | 每块几 kbit 的双端口 SRAM | 缓冲、FIFO、大查找表 |
| DSP 块（digital signal processing block） | 乘法器 + 累加器 | 滤波、矩阵运算 |
| IO 块（I/O block） | 支持多种电平标准的双向引脚 | 与板卡和外部器件接口 |
| 可配置互连（configurable interconnect） | 分段导线 + 开关盒（switch box） | 把上面这些资源按需要连起来 |

LUT 和 FF 在物理上通常被做成一对，称为**逻辑单元（logic cell，LC）**：一个 4 输入 LUT 后面挂一个可选的 D 触发器。以 iCE40 HX8K 为例，7680 个这样的逻辑单元、32 块 BRAM、外加若干 PLL，就构成了整个器件。数字以器件手册为准，不同封装只影响引脚数。

真正让 FPGA 与 ASIC 分道扬镳的是**互连**。ASIC 的连线是固定的金属；FPGA 的每个交叉点上都有一组传输门或 SRAM 单元，配置位为 1 就导通、为 0 就断开。所谓“给 FPGA 下载程序”，本质上就是把一张配置表写进这几十万到几百万个开关里。

### 一个 tile 里有什么

FPGA 的版图不是一整块，而是被切成规则的矩形，每个矩形叫一个 **tile**。tile 里放什么由它的类型决定：CLB、IO、BRAM、DSP 各自是不同"房间"。reticle 把这个层次归纳成四个名词：BEL（基本逻辑单元）、Tile（容器）、Pip（可编程开关）、RTBS（比特流容器）。

<figure markdown>
  ![BEL、Tile、Pip、RTBS 四个名词](../assets/figures/reticle/reticle-03-four-nouns.webp)
  <figcaption markdown="1">BEL 声明在每个同类型 tile 上实例化为一个 site（如 X3Y5/lc0_lut）；Pip 是 src wire → dst wire 的有向连接，bits 为空表示常开。</figcaption>
</figure>

四个名词之间是包含与并列关系，摊开画是这样：

<figure markdown>
  ![Device → Tile → BEL / Wire / Pip 的包含关系](../assets/figures/reticle/reticle-13-tile-container.webp)
  <figcaption markdown="1">BEL（查找表与触发器）和 Pip（可编程开关）都属于 Tile，二者并列、互不包含，中间靠 Wire（路由线）发生联系。</figcaption>
</figure>

这一层包含关系决定了后端所有"位置"的粒度：布局把 Cell 放到 Tile 里的 BEL site，布线在 Tile 之间的 Pip 上连线。

把上面四个名词画成电路，就是下面这样：

<figure markdown>
  ![一个 CLB tile 的内部：LUT4、DFF、PIP 与轨道](../assets/figures/fig-tile-schematic.svg)
  <figcaption markdown="1">track_A 进 tile 后先经过一个 PIP（蓝色小方块，可编程开关），再接 LUT4 的输入；LUT4 的输出经内部 wire <code>n</code> 进 DFF，DFF 的 q 再经第二个 PIP 回到 track_Y。track_B/C/D 直接进 LUT 的另外三个输入，clk 走专用网络。LUT 和 DFF 合起来是一个 BEL；两个 PIP 决定这个 tile 的布线可能性，它们的状态就是你的比特流里那几位。</figcaption>
</figure>

这四层的分工正好对应后面每一步在改什么：综合决定 BEL 里填什么逻辑，布局决定 BEL 放进哪个 tile 的哪个位置，布线决定 Pip 的通断，生成比特流只是把结果翻译成配置位。

同一个 tile 类型只声明一次，网格里有多少个同类型 tile 就实例化多少份：

<figure markdown>
  ![多个 tile 实例共享同一个 TileType 声明](../assets/figures/reticle/reticle-14-tiletype-reuse.webp)
  <figcaption markdown="1">tile type 的数量由架构文件决定，不由网格大小决定：14×18 的网格只需要 3 个声明，而不是 252 个拷贝。每个 tile 实例由 tile type 加坐标确定，例如 `X3Y5/lc0_lut`。</figcaption>
</figure>

`TileType` 的字段就是蓝图本身：`name`、`keyword`、`bit_rows / bit_cols`、`wires`、`bels`、`pips`。

### 从 tile 到图

布线器并不直接看 tile。它沿着 BEL 引脚 → Wire → Pip → BEL 的引用链找路，得到一张**资源图**（routing graph），然后在这张图上搜索。

<figure markdown>
  ![BEL 引脚、Wire、Pip 之间的引用链](../assets/figures/reticle/reticle-15-bel-and-pip.webp)
  <figcaption markdown="1">BEL 引脚之间没有直接边：中间隔着 Wire 与 Pip。所谓"容量"限制在 Wire 上，"能不能走"限制在 Pip 上。</figcaption>
</figure>

这也解释了 4.3 里那些数字的来源：容量（cap）是一条边能并行走几根线，FPGA 里通常就是 1；超容（over）就是 usage − cap。

把这条引用链一路画到比特位，起点是架构声明，终点是一个坐标：

<figure markdown>
  ![Arch → TileType → wires / bels / pips → ConfigBit 的引用关系图](../assets/figures/reticle/reticle-16-reference-chain.webp)
  <figcaption markdown="1">一条引用链贯穿语义与比特位：`bels` 的 `pins` 指向 `WireRef`，`config` 是 `Vec<ConfigEntry>`（`Cell(primitive, bits)` 或 `Tied(pin, value, bits)`）；`pips` 的 `bits: Vec<ConfigBit>` 与它们汇到同一个原子。</figcaption>
</figure>

`ConfigBit` 是贯穿 BEL 配置与 Pip 配置的统一原子，位流生成不过是往这些坐标上写位。

## 二、为什么一张查找表能装下任意组合函数

n 个输入的布尔函数一共有 $2^{2^n}$ 个：输入有 $2^n$ 种组合，每种组合的输出可以取 0 或 1，因此共有 $2^{2^n}$ 种真值表。n = 4 时：

$$
2^{2^{4}} = 2^{16} = 65536
$$

也就是说，一个 4 输入组合逻辑的全部可能性只有六万多种，而**一张 16 bit 的 SRAM 就能存下其中任意一种**：把 16 个输出位按真值表顺序写进 SRAM，把 4 个输入接到 SRAM 的 4 根地址线上，读出的那一位就是函数值。

$$
\text{LUT}_n:\ \{0,1\}^{n} \to \{0,1\}, \qquad \text{存储量} = 2^{n}\ \text{bit}
$$

这解释了两件事。第一，为什么 LUT 的输入数 n 是器件的关键指标：n 越大，一级能吸收的逻辑越多，跨级互连越少，速度越快；但存储量按 $2^{n}$ 指数增长，n = 6 时一个 LUT 就是 64 bit SRAM。第二，为什么 FPGA 综合器不关心你用 `&` 还是 `|` 写的——反正最后都变成填表。

## 三、bitstream 到底是什么

布局布线的输出不是版图，而是一个**位流文件（bitstream）**：它按器件的固定格式逐位描述“每个 LUT 的 SRAM 填什么、每个开关盒哪几个开关导通、每个 IO 用哪种电平标准”。

- `.asc` 是文本形式，一行对应一组配置位，人可以读；
- `.bin` / `.bit` 是打包后的二进制，工具直接写进芯片。

开源流程能跑通 FPGA，前提是知道这个格式。iCE40 系列之所以是开源工具链里最成熟的目标，正是因为 Project IceStorm 项目用大量实验把它的比特流逆向清楚，并以数据库形式公开；ECP5 对应的项目叫 Project Trellis。没有这份逆向工作，Yosys 与 nextpnr 再准也算不出该往哪个位上写 1。

!!! note "为什么 FPGA 的开源比 ASIC 更难"
    ASIC 的中间格式（网表、DEF、GDS）都有公开标准，各家工具能互读。FPGA 的比特流格式是厂商私有的二进制约定，没有文档。所以开源 FPGA 流程的第一步不是写算法，而是“猜格式”——这也是为什么开源支持集中在少数几个被逆向干净的器件族上。

## 四、ASIC 与 FPGA 的对比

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

## 五、从 RTL 到 LUT：三个阶段

FPGA 的综合与 ASIC 同源，只是终点不同。Yosys 的 `synth_ice40` 内部大致做三件事：

1. **通用综合**：`proc` / `opt` / `fsm` / `memory` 把 RTL 变成与工艺无关的门级网表，此时还是 `$_AND_`、`$_DFF_P_` 这类通用单元。
2. **工艺映射（technology mapping）**：调用 `abc -lut 4`，把门级网络覆盖成 4 输入查找表。这一步的关键不是“把门换成 LUT”，而是**重新划分逻辑边界**——同一条逻辑可以被切成不同形状的 LUT 树，abc 选的是级数少、连线少的那一种。
3. **打包（packing）**：把能塞进同一个逻辑单元的 LUT 与 FF 合并。LUT 的输出直接进同一个 LC 里的触发器，就不用绕出块外，这是 FPGA 时序里最划算的一次合并。

<figure markdown>
  ![FPGA 流程](../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">注意 pack 与 place 之间、route 回到 place 的那条红色虚线：布不通就退回去重放，和 ASIC 的返工回路是同一个道理。</figcaption>
</figure>

想亲眼看这一步，只需要一条命令：

```bash
# 只跑到综合：RTL → LUT4 + 触发器
yosys -p "synth_ice40 -top and_or; stat" and_or.v
# stat 的 cells 列表里会出现 SB_LUT4 与 SB_DFF（iCE40 的 LUT 和触发器原语）
# 看不到 $_AND_ / $_DFF_P_：它们已经被 abc 填进 LUT 的真值表了
# 行数视 Yosys 版本与 abc 的划分结果略有差异，两三个 LUT4 加一个 DFF 属于正常
```

## 六、时序：延迟由 LUT 与互连决定

ASIC 里一条路径的延迟大致是“单元延迟 + 线延迟”；FPGA 里则是“LUT 延迟 + 可编程互连延迟”。可编程互连要经过开关盒与分段导线，电阻电容都比定制金属大得多，因此在 FPGA 的关键路径上，**互连延迟通常占到一半以上**——LUT 本身很快，慢在绕路。这也是 FPGA 频率普遍低于同代 ASIC 的主要原因。

一级同步路径的时间约束仍然是我们熟悉的那条式子：

$$
T_{\text{clk}} \;\ge\; T_{\text{clk2q}} + T_{\text{LUT}} + T_{\text{route}} + T_{\text{setup}}, \qquad f_{\max} = \frac{1}{T_{\min}}
$$

由此得到两个实践结论：

- **$f_{\max}$ 是结果，不是输入**。工具在布局布线完成后测出关键路径，才告诉你这个设计最快能跑多少。
- **你给的频率是约束**。`nextpnr --freq 25` 的含义是“按 25 MHz 去优化布局布线”，工具会朝这个目标做时序驱动，但最终能不能达到要读报告。

需要说明的是，FPGA 的时钟网络是专用的（全局时钟树），所以时钟偏斜（skew）通常比 ASIC 小且可预测；真正难缠的是数据路径上的互连延迟与拥塞。

## 七、什么时候选 FPGA，什么时候必须 ASIC

选 FPGA 的典型理由：

- **小批量**：几十到几千片，摊不掉掩模费用；
- **需要现场升级**：设备已经装在客户机房或野外，bug 只能靠远程更新修；
- **原型验证**：先用 FPGA 把系统跑起来，验证架构和软件栈，再决定是否流片；
- **需求还会变**：协议标准没冻结，或者要同时支持多个变种。

必须走 ASIC 的典型理由：

- **大批量**：单位成本与功耗的差距会被产量放大；
- **低功耗**：电池供电、可穿戴、植入式设备，FPGA 的静态功耗无法接受；
- **高频与高集成**：几十 GHz 的 SerDes、模拟混合信号、需要把 CPU 与加速器做在同一 die 上；
- **面积敏感**：同样的逻辑，FPGA 实现要占几十倍面积。

还有一条实际经验：**先用 FPGA 验证，再决定是否流片**。绝大多数成功的 ASIC 项目，第一版功能都是在 FPGA 上跑通的；反过来，直接流片赌架构的项目失败代价极高。

## 八、快在哪一层：工具时间与周转时间

「FPGA 快」这句话经常被用错层：同一句话可能指工具跑得快，也可能指从想法到能上板的时间短，两者不是一个量级的问题。

<figure markdown>
  ![先问清楚：你说的「快」是哪一种](../assets/figures/fpga-basics/fpga-speed-01-what-kind.webp)
  <figcaption markdown="1">把「快」拆成两种口径：工具运行时间（一次 P&amp;R 要跑多久）与整体周转时间（从设计定稿到拿到可用结果）。两种口径下 FPGA 与 ASIC 的答案不一样，混着比就会得出互相矛盾的结论。</figcaption>
</figure>

<figure markdown>
  ![纯工具运行时间](../assets/figures/fpga-basics/fpga-speed-02-tool-runtime.webp)
  <figcaption markdown="1">只比工具运行时间：FPGA 的工具链更快，但 ASIC 的规模上限更高。两条曲线各有一段占优区间，规模越大，结论越偏向 ASIC 一侧。</figcaption>
</figure>

<figure markdown>
  ![整体周转时间](../assets/figures/fpga-basics/fpga-speed-03-turnaround.webp)
  <figcaption markdown="1">比整体周转时间，FPGA 是绝对优势：没有掩膜、没有流片，改一版就是重跑一遍工具再烧一次板子；ASIC 的周转里还压着制造与封装的时间。</figcaption>
</figure>

<figure markdown>
  ![差异的根源：问题结构与约束维度不同](../assets/figures/fpga-basics/fpga-speed-04-why-different.webp)
  <figcaption markdown="1">差距的根源不在工具写得好不好，而在问题本身：FPGA 是在固定的离散资源（LUT、FF、Pip）上做组合优化，ASIC 是在连续几何上做物理优化——前者的搜索空间离散、可并行，后者要处理真实的连续约束。</figcaption>
</figure>

## 九、时钟网络与 BUFG

FPGA 的时钟不走普通布线，这是它和 ASIC 时钟树最不一样的地方。

<figure markdown>
  ![为什么要插 BUFG](../assets/figures/fpga-clock/fpga-clock-06-why-bufg.webp)
  <figcaption markdown="1">同一个时钟源，两种接法：不插 BUFG 时四条分支各走各的 fabric 线，偏斜大、延时长；插入 BUFG 后走全局时钟网络，物理对称，偏斜小。下面的判定规则很实用：扇出大于 8 就插 BUFG，目标是 MMCM/PLL 输入时强制插，而 MMCM 的反馈路径（CLKFBOUT 到 CLKFBIN）不插、保持直连。</figcaption>
</figure>

<figure markdown>
  ![BUFG：全局时钟缓冲器](../assets/figures/fpga-clock/fpga-clock-07-bufg.webp)
  <figcaption markdown="1">BUFG 把时钟接入芯片出厂时就布好的全局时钟网络，再由它扇出到成百上千个触发器。与普通缓冲器相比，它走的是专用全局网络、物理上对称，所以偏斜由器件结构保证，不是软件算出来的；代价是数量有限（例如 7 系列器件约 32 个），用完无法再分配。</figcaption>
</figure>

<figure markdown>
  ![缓冲器与 BUFG 的对照](../assets/figures/fpga-clock/fpga-clock-08-buffer-vs-bufg.webp)
  <figcaption markdown="1">六行说清两者区别：本质上一个是可以放在任意逻辑位置的普通门电路、一个是位置固定的硬核资源；用途上一个服务数据/地址/复位/任意信号、一个只用于时钟；布线资源、偏斜、数量与典型用法逐行对应——BUFG 用数量与灵活性换取全芯片的低偏斜。</figcaption>
</figure>

<figure markdown>
  ![代价与边界](../assets/figures/fpga-clock/fpga-clock-09-cost-limits.webp)
  <figcaption markdown="1">缓冲器不是越多越好：每插一级都贡献自身延迟，得多了反而拖慢路径；BUFG 数量有限，用完无法再分配；不同缓冲器实例之间还有工艺偏差，要由 STA 按实际传播延迟核算。下面两张清单给出该插（扇出大于 8、MMCM/PLL 输入、需要覆盖大面积）与不该插（MMCM 反馈路径、扇出小且路径短、普通数据信号）的场景。</figcaption>
</figure>

## 十、器件是怎么描述的：从 .arch 到内存模型

前面把 FPGA 拆成 tile、BEL、Pip 看了一遍。工具链同样需要一份「这个器件长什么样」的描述，而且必须是机器可读的。在 reticle 那类实现里，它是一份文本 `.arch` 文件，解析后变成 Rust 里的内存模型。

<figure markdown>
  ![`.arch` 文本声明解析成 `src/fpga/device.rs` 中的 Rust 内存模型](../assets/figures/reticle/reticle-04-arch-to-memory.webp)
  <figcaption markdown="1">`.arch` 一份文件描述一个器件（如 `tile logic keyword logic_tile bits 118 40`），解析后进入 Rust 内存模型：`Arch` 顶层容器、`TileType` 蓝图、`BelRole` 角色、`PipDecl` 连接。</figcaption>
</figure>

文本声明负责「可编辑」，内存模型负责「可消费」，两者一一对应；工具链各阶段真正消费的是后者。

架构级还有两个字段不属于任何单个 tile，它们只说明这份描述覆盖多大的网格、覆盖哪些型号：

<figure markdown>
  ![Arch 结构树，标出 grid 与 parts 的位置](../assets/figures/reticle/reticle-08-arch-grid-parts.webp)
  <figcaption markdown="1">`grid` 与 `parts` 是架构级元数据：不在 `TileType` 内部，也不直接参与 BEL 或 Pip 的声明，只给 tile_type 的实例化提供空间框架和器件归属。</figcaption>
</figure>

<figure markdown>
  ![14 列 × 18 行的 tile 网格，左上 (0,0)、右下 (13,17)](../assets/figures/reticle/reticle-09-grid.webp)
  <figcaption markdown="1">`grid 14 18` 就是 14 列 × 18 行，左上角 `(0, 0)`、右下角 `(13, 17)`；它只有两个数字，不含任何逻辑信息。</figcaption>
</figure>

<figure markdown>
  ![`.arch` 里声明多个 part，共用同一份架构描述](../assets/figures/reticle/reticle-10-parts.webp)
  <figcaption markdown="1">`parts: Vec<String>` 每个型号占一行，如 `part "xc7a35t"`、`part "xc7a50t"`：两个型号共享同一份 fabric 结构，也就是相同的 tile type 集合与 grid 尺寸。</figcaption>
</figure>

两者的分工可以并排看：

<figure markdown>
  ![grid 与 parts 的类型、角色与资源关系对照表](../assets/figures/reticle/reticle-11-grid-vs-parts.webp)
  <figcaption markdown="1">两者角色不同：`grid: (u32, u32)` 是空间边界，决定 tile_types 实例化的坐标范围；`parts: Vec<String>` 是器件清单，不影响资源但决定架构的适用范围。</figcaption>
</figure>

关键在最后一行：两者都不存放 BEL、Pip，只为逻辑资源提供容器与索引。于是「换一个器件」只是换一份 `.arch`：布局、布线与位流生成都不必为某个器件做特殊修改。

## 下一步

理论到此为止。接下来用 [4.2 用 nextpnr 走完一条流程](nextpnr/01-nextpnr.md) 把上面这条链在命令行里走一遍：从 JSON 网表到 `.asc`，再到能烧进板子的 `.bin`。

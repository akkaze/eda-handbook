---
title: 图解：reticle 后端
description: 31 张参考幻灯片，按流水线顺序图解 reticle 的 FPGA 后端：架构数据库（.arch / parts / grid / TileType）、布局、布线、ConfigBit 与比特流生成，再到前端的统一 IR、工具链与时序模型。
---

# 图解：reticle 后端

这一页收齐了 [4.3 为什么 FPGA 布线慢](routing-slow.md) 所依据的参考幻灯片——[reticle](https://github.com/KarpelesLab/reticle)（KarpelesLab）的 FPGA 后端讲解。图片保留原作者的排版与配色（深浅主题不一），按流水线阶段排列：先讲架构数据库怎么描述器件，再讲布局、布线，最后讲配置位与比特流。

## 全流程：两条出路，共享一份网表

<figure markdown>
  ![reticle FPGA 后端流程图：综合、导出与自研后端两条路径](../assets/figures/reticle/reticle-01-backend-flow.webp)
  <figcaption>`synthesize_for` 把 IR 展平、综合、映射到 LUT 后清理重命名，输出器件原语网表；此后分成 out 路径（`export_nextpnr()` / `export_vendor()` 交给 nextpnr、Vivado）和 through 路径（Arch 指导的 `place_and_route()`）。</figcaption>
</figure>

两条路径共用同一份器件原语网表，区别只在谁来收尾：through 路径还要 `place::place()`、`route::route()`、`bitstream::generate()` 三步，最后得到 Bitstream。

这张补上这些出路在代码里的组织方式：两条路径共用同一份统一中间表示。

<figure markdown>
  ![reticle 代码架构](../assets/figures/reticle/reticle-28-code-architecture.webp)
  <figcaption>四层结构：输入层收 Verilog-2005 / SystemVerilog 与 VHDL-2008；前端层做词法、语法、语义分析与细化（Elaboration），两种语言都降级到同一个统一中间表示 IR；IR 层是架构枢纽——设计模型、验证器、可读 ID 与文本格式，仿真、综合、形式验证都从这里出发；再往下分成仿真路径（事件驱动 4-state、VCD/FST 输出、Rust 协同仿真 API）与综合实现路径（触发器/存储器/FSM 推断、AIG 逻辑优化、LUT/单元映射、综合后等价性检查，后端目标包括 FPGA 布局布线和 ASIC 的 Liberty/LEF/DEF/STA，以及 X-Ray/Apicula 比特流），形式验证另列有界模型检验、k-归纳与等价性检查。底注是贯穿支撑：IP 集成、工具链（LSP、构建缓存、HTML 原理图查看器）、C ABI 与 WebAssembly。</figcaption>
</figure>

## 布局与布线：为 Cell 找 Site，为 Net 找 Pip

<figure markdown>
  ![布局合法化与模拟退火，布线的协商拥塞与 Pip 路径](../assets/figures/reticle/reticle-02-place-and-route.webp)
  <figcaption>左边 `place::place()` 先合法化到最近的 kind 匹配 Site，再用模拟退火（交换 / 移动 / 宏移动）最小化 HPWL；右边 `route::route()` 的每条 Net 路径都是一串 Pip，拥塞靠"初期允许超容、每轮抬高被超容资源的代价"迭代消除。</figcaption>
</figure>

布局的输出是 Placement（Cell → Site），布线的输出是每条 Net 使用的 Pip 集合。约束也在图上：LUT 只能落在 `kind = lut` 的 Site 上。

布局在这套实现里展开成四步，从全局规划走到局部退火。

<figure markdown>
  ![reticle 布局：从全局规划到局部退火](../assets/figures/reticle/reticle-30-placement-stages.webp)
  <figcaption>四行对应四件事：全局布局用解析法求解连续优化，快速给出单元的大致区域，提供确定性的下降能力；模拟退火随机移动单元、计算代价变化，以一定概率接受变差的解来跳出局部最优，代价函数为半周长线长 HPWL，随温度下降从全局探索收敛到局部最优；阈值接受与概率接受不同，只确定性地接受差值在阈值范围内的移动，由 `--place-refine wander` 启用，在最终布局前做一轮微调；时序驱动把时钟路径、时钟偏斜与多周期路径约束纳入布局估算，让关键路径优先优化。底部是这四步的执行顺序。</figcaption>
</figure>

<figure markdown>
  ![reticle 布线：协商拥塞与拆线重布](../assets/figures/reticle/reticle-31-routing-loop.webp)
  <figcaption>以 PathFinder 式的协商拥塞为顶层策略、A* 搜索具体路径，循环四步：构建 Steiner 树 → A* 路径搜索 → 拥塞代价更新 → 拆线重布，迭代直至无冲突。左侧说明协商拥塞：迭代初期允许网线过度使用共享资源，拥塞资源的代价随迭代上升，迫使后续搜索选择更宽松的路径；右侧说明拆线重布：当网线布不通、或关键网线需要被占用的资源时，拆掉不重要的网线让关键线先布，被拆网线重新排队重试并有上限保证终止。底注：Steiner 树为多引脚网线构建近似最优的最短连接树，A* 与 Gridless 支持无网格布线，按占用地图与线间距规则生成拆线走线。</figcaption>
</figure>

## 四个基础名词：BEL / Tile / Pip / RTBS

<figure markdown>
  ![BEL、Tile、Pip、RTBS 四个名词的定义卡片](../assets/figures/reticle/reticle-03-four-nouns.webp)
  <figcaption>BEL 是基本逻辑单元（kind 为 lut / ff / carry / io / gb / bram），一个 BEL 声明在每个同类型 tile 上实例化为一个 site，如 `X3Y5/lc0_lut`；Pip 是 src wire → dst wire 的有向连接，`bits` 为空表示常开、布线时无需配置。</figcaption>
</figure>

RTBS 是比特流容器：4 字节魔数、紧凑自描述、内容与 `.asc` 一一对应，不是厂商配置镜像。一句话概括这四个名词的分工——BEL 决定放什么，Tile 决定放在哪，Pip 决定怎么连，RTBS 决定怎么存。

## 从 .arch 文本到内存模型

<figure markdown>
  ![`.arch` 文本声明解析成 `src/fpga/device.rs` 中的 Rust 内存模型](../assets/figures/reticle/reticle-04-arch-to-memory.webp)
  <figcaption>`.arch` 一份文件描述一个器件（如 `tile logic keyword logic_tile bits 118 40`），解析后进入 Rust 内存模型：`Arch` 顶层容器、`TileType` 蓝图、`BelRole` 角色、`PipDecl` 连接。</figcaption>
</figure>

文本声明负责"可编辑"，内存模型负责"可消费"，两者一一对应；工具链各阶段真正消费的是后者。

## device.rs 的核心类型

<figure markdown>
  ![`device.rs` 中的 Arch、TileType、BelRole、BramModeLayout、WireDecl/PipDecl](../assets/figures/reticle/reticle-05-device-rs-types.webp)
  <figcaption>`Arch` 持 `parts`、`grid: (width, height)`、`tile_types: Vec<TileType>`；`TileType` 的 `bit_rows / bit_cols` 决定该 tile 位图大小；`BelRole` 用枚举为 BEL 赋语义角色（Lut、Mmcm、Bscan、Icap 等）。</figcaption>
</figure>

分工很清楚：TileType 是蓝图，BelRole 给语义，ConfigBit 落到比特位置。`WireDecl { name, dx, dy }` 和 `PipDecl { src, dst, bits }` 则负责几何与开关。

## 文本声明与内存类型一一对应

<figure markdown>
  ![`.arch` 关键字与内存类型的对应表](../assets/figures/reticle/reticle-06-arch-decl-to-type.webp)
  <figcaption>每个 `.arch` 关键字都落到一个内存类型：`device / arch` → `Arch`，`tile` → `TileType`，`wire` → `WireDecl`，`bel` → `BelDecl`（含 kind 与 role），`pip` → `PipDecl`，`config` / `tied` → `ConfigEntry`。</figcaption>
</figure>

于是"换器件只换 .arch 文件"：新增器件只需写一份 `.arch`，Rust 类型不必为某个器件做特殊修改，布局布线比对特流自动适配。

## Arch 与 TileType：扁平的蓝图

<figure markdown>
  ![Arch 与 TileType 的字段结构](../assets/figures/reticle/reticle-07-arch-tiletype-blueprint.webp)
  <figcaption>`.arch` 刻意扁平：成员之间用显式的 tile type 名称互相引用。`TileType` 下是三类成员 `wires` / `bels` / `pips`，wire 的 `span` 还能跨 tile 延伸，如 `span 4 0` 向列方向延伸 4 个 tile。</figcaption>
</figure>

注意 `Asc_device`、`globals` 也在 Arch 层：它们不属于任何单个 tile，而是整份架构的全局信息。

## Arch 里的 grid 与 parts

<figure markdown>
  ![Arch 结构树，标出 grid 与 parts 的位置](../assets/figures/reticle/reticle-08-arch-grid-parts.webp)
  <figcaption>`grid` 与 `parts` 是架构级元数据：不在 `TileType` 内部，也不直接参与 BEL 或 Pip 的声明，只给 tile_type 的实例化提供空间框架和器件归属。</figcaption>
</figure>

一句话：`grid` 说明把 tile 实例化到多大的网格上，`parts` 说明这份网格适用于哪些芯片。

## grid：物理空间的尺寸

<figure markdown>
  ![14 列 × 18 行的 tile 网格，左上 (0,0)、右下 (13,17)](../assets/figures/reticle/reticle-09-grid.webp)
  <figcaption>`grid 14 18` 就是 14 列 × 18 行，左上角 `(0, 0)`、右下角 `(13, 17)`；它只有两个数字，不含任何逻辑信息。</figcaption>
</figure>

`grid` 只规定物理空间有多大、有效坐标是什么，具体每个位置上有什么，要看 tile type。

## parts：适用器件的清单

<figure markdown>
  ![`.arch` 里声明多个 part，共用同一份架构描述](../assets/figures/reticle/reticle-10-parts.webp)
  <figcaption>`parts: Vec<String>` 每个型号占一行，如 `part "xc7a35t"`、`part "xc7a50t"`：两个型号共享同一份 fabric 结构，也就是相同的 tile type 集合与 grid 尺寸。</figcaption>
</figure>

`parts` 决定这份架构描述覆盖哪些器件型号，是一个适用范围声明而非资源声明。

## grid 与 parts 只是元数据

<figure markdown>
  ![grid 与 parts 的类型、角色与资源关系对照表](../assets/figures/reticle/reticle-11-grid-vs-parts.webp)
  <figcaption>两者角色不同：`grid: (u32, u32)` 是空间边界，决定 tile_types 实例化的坐标范围；`parts: Vec<String>` 是器件清单，不影响资源但决定架构的适用范围。</figcaption>
</figure>

关键在最后一行：两者都不存放 BEL、Pip，只为逻辑资源提供容器与索引。

## tile type 的数量由数据库决定

<figure markdown>
  ![三种架构描述对应的 tile type 数量](../assets/figures/reticle/reticle-12-tiletype-count.webp)
  <figcaption>`tile_types.len()` 只由文件里的声明条目数决定：合成测试架构只有 1 个；7 系列 tilegrid 有 CLB、IO、BRAM、DSP、CMT 等；UltraScale+ 再加上 CAR 与时钟。</figcaption>
</figure>

所以 reticle 里没有内建的 `enum TileType`，也没有固定总数——它只负责解析与复用。

## Tile 是空间容器

<figure markdown>
  ![Device → Tile → BEL / Wire / Pip 的包含关系](../assets/figures/reticle/reticle-13-tile-container.webp)
  <figcaption>BEL（查找表与触发器）和 Pip（可编程开关）都属于 Tile，二者并列、互不包含，中间靠 Wire（路由线）发生联系。</figcaption>
</figure>

这一层包含关系决定了后端所有"位置"的粒度：布局把 Cell 放到 Tile 里的 BEL site，布线在 Tile 之间的 Pip 上连线。

## TileType：一次声明，多处复用

<figure markdown>
  ![多个 tile 实例共享同一个 TileType 声明](../assets/figures/reticle/reticle-14-tiletype-reuse.webp)
  <figcaption>tile type 的数量由架构文件决定，不由网格大小决定：14×18 的网格只需要 3 个声明，而不是 252 个拷贝。每个 tile 实例由 tile type 加坐标确定，例如 `X3Y5/lc0_lut`。</figcaption>
</figure>

`TileType` 的字段就是蓝图本身：`name`、`keyword`、`bit_rows / bit_cols`、`wires`、`bels`、`pips`。

## BEL 与 Pip 只是间接关联

<figure markdown>
  ![信号从 BEL 引脚进入 Wire，经 Pip 逐段导通到另一个 BEL](../assets/figures/reticle/reticle-15-bel-and-pip.webp)
  <figcaption>BEL 是功能点、Pip 是开关、Wire 是导线：BEL 引脚接到 Wire，Pip 连接两根 Wire，信号被逐段导通；BEL 与 Pip 不互相嵌套。</figcaption>
</figure>

这解释了为什么布线器只需要在 Pip 图上找路，却仍需从 BEL 引脚出发——起点和终点都是 BEL 的引脚，中间的路径全是 Pip。

## 从 Arch 到 ConfigBit 的引用链

<figure markdown>
  ![Arch → TileType → wires / bels / pips → ConfigBit 的引用关系图](../assets/figures/reticle/reticle-16-reference-chain.webp)
  <figcaption>一条引用链贯穿语义与比特位：`bels` 的 `pins` 指向 `WireRef`，`config` 是 `Vec<ConfigEntry>`（`Cell(primitive, bits)` 或 `Tied(pin, value, bits)`）；`pips` 的 `bits: Vec<ConfigBit>` 与它们汇到同一个原子。</figcaption>
</figure>

`ConfigBit` 是贯穿 BEL 配置与 Pip 配置的统一原子。因此换一个新器件只需提供新的 `.arch` 数据库，比特流模块无需修改。

## 四个阶段共享同一个数据库

<figure markdown>
  ![设备数据库被布局器、布线器、比特流生成器、时序分析器四处消费](../assets/figures/reticle/reticle-17-four-consumers.webp)
  <figcaption>同一份器件知识，各取所需：布局器用 `BelRole` 判断 BEL 能否容纳该类逻辑（决定放在哪），布线器用 `PipDecl` 建资源图（决定怎么连），比特流生成器收集 `ConfigBit`（决定写哪些位），时序分析器按 `BelRole` 选延迟模型（决定每条弧多快）。</figcaption>
</figure>

器件知识的唯一来源是 `Arch`，四个阶段只读不改——这也是这套后端能把"器件支持"和"算法"解耦的原因。

## ConfigBit：把配置语义翻译成一个坐标

<figure markdown>
  ![Pip 开关与 LUT4 / DFF 需要置位的比特，ConfigBit 是 tile 位图中的一个格子](../assets/figures/reticle/reticle-18-configbit-coord.webp)
  <figcaption>LUT4 与 DFF 只占选中原语时需要置位的那几位，常开连接干脆不需要配置位；`ConfigBit (row, col)` 最终只是 tile 位图里的一格。</figcaption>
</figure>

比特流模块只按坐标写位，不理解位的含义；语义全在架构数据库那边。

## 从配置语义到比特位置（含 RTBS 头）

<figure markdown>
  ![ConfigEntry::Cell / Tied / PipDecl.bits 归一到 ConfigBit，以及 RTBS 文件格式](../assets/figures/reticle/reticle-19-configbit-to-bit.webp)
  <figcaption>语义侧三种来源（`ConfigEntry::Cell`、`ConfigEntry::Tied`、`PipDecl.bits`）归一到 `ConfigBit (row, col)`，落进"行主序、每字节低位优先"的 tile 位图；右侧是 RTBS 布局：4 字节魔数、1 字节版本、device 字符串、tile 数量，每个 tile 再写坐标、keyword、位图行列与 `rows × cols / 8` 字节数据。</figcaption>
</figure>

全程小端序，`.asc` 与 RTBS 携带完全相同的比特位——两种输出只是外壳不同。

## 比特流生成：写出配置位

<figure markdown>
  ![比特流生成：从 Placement 与 Pip 集合收集 ConfigBit，输出 .asc 与 RTBS](../assets/figures/reticle/reticle-20-bitstream.webp)
  <figcaption>输入是 Placement（Cell → Site，如 `INIT`）和每条 Net 的 Pip 集合；收集阶段按 Arch 查表——`BelDecl.ConfigEntry` 给出该 BEL 上原语对应的位，`PipDecl.bits` 给出使用该 Pip 需置位的位，按 `bit_rows × bit_cols` 摆进位图。</figcaption>
</figure>

输出两种形式：IceStorm 风格的 `.asc` 文本，以及带 `magic: RTBS` 头的二进制容器（小端序、行主序、低位优先）。生成器不需要理解 LUT 或 Pip 的语义，只按 `ConfigEntry` 与 `Pip.bits` 写入。

## 前端：IR 与工具链

上面全部是后端。最后两张回到流水线的上游：Verilog / VHDL 先被解析成一份统一的设计 IR，综合、形式验证、时序分析与 IP 集成都从这份 IR 出发。它们排在这里不是为了顺序，而是为了让后端先读完后端。

<figure markdown>
  ![统一设计 IR：前端生产、IR、后端消费](../assets/figures/reticle/reticle-21-frontend-ir.webp)
  <figcaption>左侧两条前端都走同一条路：verilog / vhdl 前端各自「词法 → 语法 → 语义 → 细化」，汇入中间的统一设计 IR。IR 的中心是 `Design = Module 的 arena`（带可选 top），里面并列八类节点：Net / NetId、Memory / MemoryId、Expr /、Instance / InstanceId、MetainfoId、ProcessId、Cell / CellId，每类各带自己的类型化值。右侧是消费方：sim、synth、formal、timing、fpga、viewer、cache。底注两点：混合语言设计无需特殊处理（你仿真的就是我所综合的）；arena + Copy id 让克隆、序列化、差分比较都便宜，也是增量编译的基础。</figcaption>
</figure>

<figure markdown>
  ![综合、形式验证、时序与 IP 集成四个工具面](../assets/figures/reticle/reticle-22-frontend-toolchain.webp)
  <figcaption>四张卡片对应 IR 之上的四个工具面：synth 分三步（行为降级把 Process 与连续赋值重写为组合网络、把算术单元降为门；优化循环 Fsm 推断 → Merge → ConstFold → WReduce → FFopt → Dce 产出 AIG；工艺映射把 AIG 映到 LUT 或原语网络，再用 miter 与模拟做映射后验证）；formal 用自研 CDCL SAT，含 bit-blaster 编码 CNF、有界模型检验与 k-归纳、等价性检查，Trace 可导出 VCD；timing 有 sta（到达/要求时间、ClockSpec、TimingOptions、ClockMode）与 cdc（回溯时钟源、找跨域交叉、判断是否被同步器保护）；ip 集成给出 manifest、resolve（依赖图与版本选择，产出 `reticle.lock`）、bus、interconnect 与 interface 宏。</figcaption>
</figure>

## 全流程：从网表到时序收敛

前面按阶段拆开看，这张把四个阶段串成一条闭环。

<figure markdown>
  ![核心流程：从网表到时序收敛](../assets/figures/reticle/reticle-27-core-flow.webp)
  <figcaption>网表先进 pack（把细粒度单元装进 BEL），再 place（模拟退火式布局，代价含线长与时序），然后 route（协商式布线主循环，资源冲突时反复拆线重布），最后进 timing_closure 做时序收敛；收敛不达标就带着时序反馈回到布局与布线，形成闭环。四个阶段共享同一份架构数据（.arch 里的 grid 与 TileType），所以每一步都能算出真实的延迟与占用。</figcaption>
</figure>

把这条闭环再画成一张流水线，能看清每一步的输出是什么。

<figure markdown>
  ![子图 A：总流水线](../assets/figures/reticle/reticle-29-pipeline.webp)
  <figcaption>综合后网表（IR + 约束）分三段：① 解析布局 → 模拟退火 → 阈值接受细化，输出每个单元的坐标 $(x,y)$；② 协商拥塞迭代（A* 搜索 + 拆线重布），输出每根网线的资源路径，也就是实际走线；③ 时序提取与 STA，算出每条路径的 slack、识别关键路径。若 slack 小于 0，就带着时序反馈回到布局与布线再跑，最后才输出比特流与报告。</figcaption>
</figure>

## 时序模型：DelayModel 与三种实现

时序图只说明「谁连谁」，要知道「多慢」，边上必须有权重；而权重来自时序模型。

<figure markdown>
  ![Timing 模型在 reticle 流程中的位置](../assets/figures/reticle/reticle-23-timing-model-position.webp)
  <figcaption>从综合后网表出发：先构建时序图（节点是引脚，边是 cell arc / net arc），此时边上只有连接关系、没有延迟数值；再对每条弧查询 DelayModel，得到 rising/falling × max/min 以及 slew，成为带权时序图；最后由 STA 做前向到达时间、后向要求时间，得到 slack 与 $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$、$f_{\max}=1/T_{\min}$。底注：没有 Timing 模型，时序图只说明谁连谁，算不出多慢、更给不出频率。</figcaption>
</figure>

<figure markdown>
  ![DelayModel 接口只回答四类问题](../assets/figures/reticle/reticle-24-delaymodel-interface.webp)
  <figcaption>接口被刻意做窄：cell_arc（单元类型、输入引脚、输出引脚、输入 slew、输出负载 → rising/falling 的 max、min、slew）、net_arc（线网与负载 → max_delay、min_delay）、pin_capacitance（引脚电容，影响前级延迟）、constraint（触发器 → setup、hold）。模型不知道时序图拓扑，只被查询；遍历归 STA，给数归模型。底部点明：UnitModel、LibertyModel、FpgaModel 都实现这四个查询。</figcaption>
</figure>

<figure markdown>
  ![每条弧携带的延迟参数](../assets/figures/reticle/reticle-25-arc-delay-params.webp)
  <figcaption>一条 cell arc 的返回结构拆成两列：rising 的 max_delay 0.313 ns、min_delay 0.201 ns、slew 0.045 ns，falling 的 0.297 ns、0.188 ns、0.041 ns。下半部分画级联传播——单元 A 的输出 slew 成为单元 B 的输入 slew，延迟 → slew → 下一级延迟形成链式依赖。底注解释为什么分 max/min（setup 走最慢、hold 走最快）与 rising/falling（拉高拉低可能不对称，单边沿建模会漏掉违例）。</figcaption>
</figure>

<figure markdown>
  ![三种模型实现与精度层级](../assets/figures/reticle/reticle-26-three-models.webp)
  <figcaption>同一接口、三种实现：UnitModel 令 cell arc delay = 1、net arc delay = 0，手算可验证但不反映真实器件，用于单元测试或无工艺库时的默认；LibertyModel 读 `.lib` 二维查找表（轴为输入转换时间与输出负载），双线性插值得到延迟与输出 slew，是 ASIC 路径；FpgaModel 按原语索引 SB_LUT4、TRELLIS_FF、MUXF7/MUXF8、BRAM，表外原语回退 UnitModel，占位符中的数字只是占位，不是表征数据。越往下越贴近真实硅片，也越依赖工艺数据。</figcaption>
</figure>

## 说明

图由 reticle 项目作者制作，此处按原文使用；文字标注为中文，英文页共用同一批图。图片本身保留原始配色（部分为深色主题），未被重新绘制。想看这些结构对应的性能后果，回到 [4.3 为什么 FPGA 布线慢](routing-slow.md)。

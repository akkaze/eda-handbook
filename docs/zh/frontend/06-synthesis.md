---
title: 逻辑综合
description: 综合先展开、后优化、再映射到工艺库；本节跟着 Yosys 的 pass 走一遍，讲清 AIG 映射、SDC 约束与面积时序取舍。
---

# 逻辑综合

本节要回答「RTL 是怎么变成门」这个问题。读完你应该能手工跑完一条 Yosys 综合流程、说清每个 pass 做了什么、看懂 `stat` 报告，并知道网表离流片还差哪几步。

## 综合的三步

把综合拆开看只有三步，所有综合器（Yosys、Design Compiler、Genus）都走同一条路：

1. **展开（elaborate）**：读入 RTL，展开模块层次，把 `parameter` 代进去，把 `generate` 展开，得到一个扁平的、只有基本单元的中间表示。这一步之后已经没有「模块」了，只有网和单元。
2. **与技术无关的优化（technology-independent optimization）**：常量传播、死代码消除、公共子表达式共享、状态机重编码、可选的算术结构选择（如把 `a*3` 变成 `a<<1 + a`）。这一步只看布尔逻辑，不知道世界上有 `nand2_1` 这种东西。
3. **工艺映射（technology mapping）**：把逻辑结构映射成工艺库（.lib）里真实存在的单元。同一个逻辑功能可能有七八种实现（`and2` / `nand2` / `oai21` …），选哪一个由面积、延迟和驱动能力决定。

关键是第三步不能改变前两步定下的行为。综合器在优化时不停地在「改写结构」和「保持等价」之间切换，而等价这件事由[2.4 形式验证与等价检查](07-formal.md)来验收。

Yosys 把这三步落到具体的 Pass 分组上：轻量优化高频跑、粗粒度结构识别、存储与映射，全部经由同一份 RTLIL（Yosys 的内部中间表示，所有 pass 都读写它）中转。

<figure markdown>
  ![Yosys 的核心 Pass 与 RTLIL](../assets/figures/frontend/yosys-02-rtlil-core.webp)
  <figcaption markdown="1">所有 Pass 读写同一份 RTLIL，不依赖私有的中间格式。</figcaption>
</figure>

- **轻量优化（高频执行）**：`opt_expr` 常量折叠与 MUX 化简、`opt_merge` 相同单元合并、`opt_clean` 清除冗余。
- **粗粒度结构识别**：`alumacc` 提取 ALU（arithmetic logic unit，算术逻辑单元）与 MACC（multiply-accumulate，乘加单元），资源共享让互斥条件下的运算单元共用一份，`fsm_extract` 识别状态机（FSM，finite state machine，用几个寄存器的编码值表示当前处在哪个阶段）。
- **存储器**：`memory_collect` 合并多端口、`memory_map` 展开成触发器与逻辑，两者之间来回迭代。
- **映射与逻辑优化**：`techmap` 模板替换、`abc` / `abc9` 做细粒度优化与映射。
- 分工的一句话：Yosys 负责框架、调度、粗粒度综合与模板映射，细粒度布尔优化交给 ABC。

<figure markdown>
  ![门级网表：门实例、端口与连接它们的网络](../assets/figures/netlist/netlist-01-gate-level.webp)
  <figcaption markdown="1">综合之后电路只剩三样东西——实例（U2、FF1）、端口，以及把端口连起来的网络（n1、n2）；延迟不在网表里，在标准单元的时序库里。</figcaption>
</figure>

- 实例是「某个标准单元在这里出现一次」：U2 是一个或门，FF1 是一个触发器；同一种单元可以出现很多次。
- 端口分输入（A、B、CLK）、输出（Y）与内部节点；网络就是一根电气连接，n1 与 n2 是两个不同的网。
- 网表只描述连接关系，不含几何与延迟；同一份网表换一个时序库，算出来的频率会完全不同。

## 综合器在工具链里的位置

三步之外还有一层：综合不是独立程序，而是「前端交出的一份中间表示」之上的一个消费者。reticle 的代码分层把这一点摆得很直白——输入层进前端层，两种语言在 IR 层汇合，IR 之上才是仿真、综合、形式验证与后端。

<figure markdown>
  ![reticle 代码架构](../assets/figures/reticle/reticle-28-code-architecture.webp)
  <figcaption markdown="1">reticle 代码架构的四层结构：输入层与前端层汇入 IR 层，再分叉到仿真与实现两条路径。</figcaption>
</figure>

- 输入层收 Verilog-2005 / SystemVerilog 与 VHDL-2008；前端层做词法、语法、语义分析与细化（Elaboration），两种语言都降级到同一个统一中间表示 IR。
- IR 层是架构枢纽——设计模型、验证器、可读 ID 与文本格式，仿真、综合、形式验证都从这里出发。
- 再往下分成仿真路径（事件驱动 4-state、VCD/FST 输出、Rust 协同仿真 API）与综合实现路径（触发器/存储器/FSM 推断、AIG 逻辑优化、LUT/单元映射、综合后等价性检查，后端目标包括 FPGA 布局布线和 ASIC 的 Liberty/LEF/DEF/STA，以及 X-Ray/Apicula 比特流）。
- 形式验证另列有界模型检验、k-归纳与等价性检查；底注是贯穿支撑：IP 集成、工具链（LSP、构建缓存、HTML 原理图查看器）、C ABI 与 WebAssembly。

同一层 IR 之上并排放着四张面孔，综合只占其中一个：

<figure markdown>
  ![综合、形式验证、时序与 IP 集成四个工具面](../assets/figures/reticle/reticle-22-frontend-toolchain.webp)
  <figcaption markdown="1">四张卡片对应 IR 之上的四个工具面：synth、formal、timing 与 ip 集成。</figcaption>
</figure>

- synth 分三步：行为降级把 Process 与连续赋值重写为组合网络、把算术单元降为门
- 优化循环 Fsm 推断 → Merge → ConstFold → WReduce → FFopt → Dce 产出 AIG
- 工艺映射把 AIG 映到 LUT 或原语网络，再用 miter（把两侧同名输出逐一异或、再全部或起来的等价比较电路）与模拟做映射后验证。
- formal 用自研的 SAT 核心（CDCL，conflict-driven clause learning，带冲突学习的求解流程），含 bit-blaster（位爆破：把位向量运算展开成纯布尔子句）编码 CNF（conjunctive normal form，合取范式，SAT 求解器的输入形式）、有界模型检验与 k-归纳、等价性检查，Trace 可导出 VCD。
- timing 有 sta（到达/要求时间、ClockSpec、TimingOptions、ClockMode）与 cdc（回溯时钟源、找跨域交叉、判断是否被同步器保护）。
- ip 集成给出 manifest、resolve（依赖图与版本选择，产出 `reticle.lock`）、bus、interconnect 与 interface 宏。

这也解释了为什么本书把形式验证紧挨着综合讲：两者吃的是同一份东西，一个改写它，一个证明改写前后等价。

## Yosys 手工流程
```bash
# 用环境变量指到 sky130 的高密度标准单元库（实际路径随 PDK 安装方式变化，
# SkyWater PDK 里通常在 libs.ref/sky130_fd_sc_hd/lib/ 下）
export PDK=/opt/pdk/sky130A
LIB=$PDK/sky130_fd_sc_hd__tt_025C_1v80.lib

# 一条流水线跑到底，每一段的作用见下面的表
yosys -p "read_verilog and_or.v; hierarchy -check -top and_or; proc; flatten; opt; techmap; opt; abc -liberty $LIB; stat; write_verilog mapped.v"
# 期望 stat 里出现 nand2_1 3 个、inv_1 1 个、dfxtp_1 1 个（单元数随库与版本变化）
# 生成的 mapped.v 里全是 sky130_fd_sc_hd__* 单元，不再有 assign 与 always

```

把这一串写进 `synth.ys` 再 `yosys -s synth.ys` 效果相同：`synth` 脚本本身也只是这条流水线的封装。

| pass | 作用 | 不做会怎样 |
| --- | --- | --- |
| `read_verilog` | 语法解析，产出 RTLIL | — |
| `hierarchy -check` | 展开层次、检查端口方向冲突、确定顶层 | 多顶层时后续 pass 无法确定对象 |
| `proc` | 把 `always` 拆成 mux / dff / latch | 后面的优化不认识过程块 |
| `flatten` | 内联子模块 | 跨层次常量传播失效，优化变保守 |
| `opt` | 常量传播、死代码消除、信号合并 | 面积虚高，映射出多余单元 |
| `techmap` | 字级单元拆成门级内部单元 | `abc` 拿不到它能处理的形式 |
| `abc` | 逻辑优化 + 工艺映射 | 网表里没有真实单元名，后端不认 |
| `write_verilog` | 导出网表 | 产物无法交给下一步 |

Yosys 的 `synth` 脚本就是上面这一串的封装，外加 memory / fsm / share / alumacc 等针对存储器、状态机和算术的专项优化。手工跑 pass 的意义不在于替代 `synth`，而在于**你能随时停下来看中间结果**。

把这条流水线画成图，就是这样：每个 Pass 读写同一份 RTLIL，图上那些「宏」只是帮你调度若干子 Pass。

<figure markdown>
  ![Yosys：算法积木与脚本调度](../assets/figures/frontend/yosys-01-passes.webp)
  <figcaption markdown="1">所有 Pass 读写的都是同一份 RTLIL，宏命令只负责调度子 Pass。</figcaption>
</figure>

- 前端只做一次 `AST → RTLIL`（AST 是抽象语法树，源码解析后的树形结构）；RTLIL 的五类对象是 `Module` / `Cell` / `Wire` / `SigSpec` / `Process`，此后所有 Pass 都在这套对象上读写，阶段之间无缝衔接。
- 主干 Pass：`hierarchy → proc → opt → memory → fsm → alumacc / 资源共享 → techmap → abc / abc9 → opt_clean → write_verilog`（或 `write_json` / EDIF）。
- 四个宏各管一组 Pass：`opt`（`opt_expr` / `opt_merge` / `opt_clean`）、`memory`（`memory_collect` 加 `memory_map`，或直接做 BRAM（block RAM，FPGA 里固化的存储块）硬推断）、`fsm`（`fsm_extract` / `fsm_optimize` / `fsm_recode`）、映射（`techmap` 模板替换加 `abc` / `abc9`）。
- `abc` 与 `abc9` 的差别在时序感知：前者用单元延迟模型做 AIG 覆盖，后者额外处理 DFF、组合盒与多时钟设计，能给出更优映射。

## AIG 与工艺映射

工艺库里没有 `or` 门。这不是巧合——CMOS 的反相特性让 NAND 与 NOR 比 AND / OR 更便宜，所以库只提供带取反的单元。综合器内部的表示（AIG，and-inverter graph，与反相图）也因此只允许两种东西：二输入 AND 节点，以及边上的取反标记。

$$\mathrm{OR}(x,y) = \lnot(\lnot x \cdot \lnot y)$$

一个 OR 在 AIG 里是「两个取反输入进一个 AND，输出再取反」；落到库上只需要一级 `nand2_1`——它的输出自带取反，两个输入接取反后的信号，合起来正好是 OR。反相不占单元，可以来自上游 `nand2_1` 的输出；如果没有现成的反相可用，就得各自补一个 `inv_1`，这也解释了 `and_or` 里那唯一一个反相器。

<figure markdown>
  ![AIG 到库单元](../assets/figures/fig-aig-mapping.svg)
  <figcaption markdown="1">看三件事：OR 先被拆成 AND + 取反；取反不占单元，只是边上的标记；最后落成一级 nand2_1——这就是「库单元只有 nand」却仍能实现任意逻辑的原因。</figcaption>
</figure>

`and_or` 的 `(a & b) | (~c & d)` 是典型的 AND-OR 结构，映射后自然变成 NAND-NAND：3 个 `nand2_1` 加 1 个 `inv_1`，比「两个 and + 一个 or」少一层。

## 映射链：从 RTLIL 到物理单元

`techmap` 与 `abc` 不是两个孤立步骤，而是一条五段链；ASIC 与 FPGA 在第四步分叉。

<figure markdown>
  ![Yosys 映射链：从 RTLIL 到物理单元](../assets/figures/frontend/yosys-03-map-chain.webp)
  <figcaption markdown="1">techmap 做粗到细的模板替换，ABC 做细到工艺的覆盖搜索。</figcaption>
</figure>

- **① RTLIL 粗粒度单元**：`$add`（8 bit 加法器）、`$mux`（2:1 多路选择器）、`$dff`（8 bit 寄存器）、`$mem_v2`（256×8 存储器）。
- **② `techmap` 模板匹配**：`$add` 展成进位链（`$_AND_` + `$_XOR_` + `$_MUX_`），`$mux` 落成 `$_MUX_`，`$dff` 落成 `$_DFF_P_`。
- **③ 内部单比特门级库**：`$_AND_` / `$_XOR_` / `$_MUX_` / `$_NOT_`、`$_DFF_P_` / `$_DFFE_PP_`，以及 `$_AOI3_` / `$_OAI3_` 这类复合门。
- **④ ABC / ABC9 细粒度映射**：`abc -liberty` 落 ASIC 标准单元，`abc -lut 4` 落 FPGA 的 4 输入查找表。
- **⑤ 物理落点**：ASIC 是 `NAND2_X1` / `DFF_X1` / `AOI21_X2`，FPGA 是 LUT4 / FDRE / CARRY4 / BRAM / DSP（FPGA 里固化的乘加硬块）；存储器另走 `memory_map` 或 BRAM 推断这条独立分支。

`techmap` 这一步值得单独看：它是确定性规则匹配，不涉及启发式搜索。

<figure markdown>
  ![techmap 模板匹配：规则匹配与替换](../assets/figures/frontend/yosys-04-techmap.webp)
  <figcaption markdown="1">映射规则本身就是 Verilog，`techmap_celltype` 指定它匹配哪类内部单元。</figcaption>
</figure>

- 规则写在 `techmap.v` 里，用 Verilog 模块描述「替换后长什么样」，属性 `(* techmap_celltype = $add *)` 指定它匹配哪类单元。
- 流程是：扫描 RTLIL 里每个 Cell → 按 cell type 找匹配规则 → 把 `WIDTH` / `A_WIDTH` / `B_WIDTH` 等参数从原 Cell 绑定过去 → 展开规则里的逻辑，生成新的内部 Cell。
- 例子里一个 `Cell: $add`（`WIDTH=8`，端口 `A[7:0]`、`B[7:0]`、`Y[7:0]`）被换成 8 个 `$_XOR_`、8 个 `$_AND_` 与进位链连接。
- 规则可以自定义：写一份自己的映射文件再 `techmap -map my.v`，就能把内部单元映射到自研原语。

ASIC 一侧，最后一跳由 `abc -liberty` 完成：

<figure markdown>
  ![ASIC 映射分支：abc -liberty 与标准单元库](../assets/figures/frontend/yosys-05-asic-branch.webp)
  <figcaption markdown="1">内部单比特门级库经 AIG 重写与工艺映射，落到 Liberty 单元。</figcaption>
</figure>

- 输入是内部单比特门级库（`$_AND_` / `$_OR_` / `$_MUX_` / `$_DFF_P_` / `$_AOI3_` …）。
- `abc -liberty` 做两件事：先 AIG 重写与平衡（布尔优化），再在库里做覆盖搜索、按面积与延迟权衡选单元。
- 输出是 Liberty 标准单元（`NAND2_X1` / `NOR2_X1` / `MUX2_X1` / `DFF_X1` / `AOI21_X1` …），再由 `write_verilog` 写成门级网表。
- `abc9` 额外带时序感知，对 DFF、组合盒与多时钟设计能给出更好的映射。

一段 4 位加法器走一遍，同一份逻辑会看到四种表示：

<figure markdown>
  ![一段 4 位加法器网表走完 Yosys 映射链](../assets/figures/frontend/yosys-06-adder-case.webp)
  <figcaption markdown="1">行为描述 → RTLIL 粗粒度单元 → 单比特内部单元 → 标准单元网表。</figcaption>
</figure>

- Verilog 行为描述只有一句 `assign {cout, sum} = a + b + cin;`（位宽 4）。
- RTLIL 里只剩一个 `$add` 单元（`width 4`，`A` / `B` / `Y` 各 4 位），结构没有展开。
- `techmap` 之后是单比特内部单元：`$_XOR_` / `$_AND_` / `$_MUX_` 拼成进位链，粗粒度结构在这一步丢失。
- `abc -liberty` 之后是标准单元网表：`XOR2_X1`、`AND2_X1`、`MUX2_X1`、`AOI21_X1`、`DFF_X1`，可以直接交给后端。
- 两个工具读写的是同一份 RTLIL：techmap 做粗到细的确定性替换，abc 做细到工艺的覆盖搜索。

## 综合的输入不止 RTL

只给 RTL，综合器不知道「快」是什么意思。完整的输入是三样：

- **RTL**：功能；
- **工艺库（.lib）**：有哪些单元、每个单元多大、多快、输出多强；
- **时序约束（.sdc）**：时钟多快、输入从哪来、输出要给下游留多少时间。
```tcl
# and_or 的最小约束集；没有这些，综合器只能按「随便多慢都行」来优化
create_clock -name clk -period 10 [get_ports clk]        # 100 MHz，周期是时序的唯一标尺
set_input_delay  -clock clk 2.0 [get_ports {a b c d}]   # 上游到本模块输入已用掉 2 ns
set_output_delay -clock clk 2.0 [get_ports q]           # 下游还需要 2 ns，本模块不能占满整周期
set_driving_cell -lib_cell inv_1 [get_ports {a b c d}]  # 输入端由什么驱动，决定输入转换时间
set_load 0.01 [get_ports q]                             # 输出挂多大电容，决定输出延迟

```

这些数字是**约束**不是实测值，具体取值随工艺与设计而定。`create_clock` 与两条 delay 决定了时序预算：留给组合逻辑的只有 $10 - 2 - 2 = 6$ ns。

<figure markdown>
  ![层次化网表：顶层例化子模块，用网线连接端口](../assets/figures/netlist/netlist-02-hierarchy.webp)
  <figcaption markdown="1">顶层只做两件事——把子模块例化进来，再用网线把各自的端口接起来；这层模块边界在展平后就消失了。</figcaption>
</figure>

- 模块内部只看得见自己的端口（clk、rst、d、q），看不见外面的 w1、w2。
- 例化名 u_a、u_b 让同一份模块定义可以出现多次，这是层次化复用的基础。
- 展平（flatten）之后只剩一张单层的实例—网络表，综合与时序分析通常都在展平后的图上做。

## 面积、时序、功耗的三角

三者不能同时最优，原因很物理：把门做大能变快，但面积和动态功耗一起涨；把逻辑级数压少能变快，但往往要更多并行单元；降低翻转率能省功耗，但那要改架构，综合管不了。

`abc` 的脚本选择就是这个取舍的旋钮：

| 目标 | 做法 | 代价 |
| --- | --- | --- |
| 面积优先 | `abc -liberty $LIB -script +strash;dch,-f`（多做结构平衡，减少节点） | 逻辑级数变多，路径变长 |
| 延迟优先 | `abc -liberty $LIB -D` 加一个目标延迟（单位 ns，按关键路径代价映射） | 单元变大变多，面积上升 |
| 默认 | `abc -liberty $LIB`（Yosys 内置脚本，折中） | 两头都不极致 |
```bash
# 面积优先：同样的功能，单元更少
# -script 的值要用单引号包住，否则 yosys 会把里面的 ; 当成自己的命令分隔符
yosys -p "read_verilog and_or.v; synth -top and_or; abc -liberty $LIB -script '+strash;dch,-f'; stat"
# 期望 Number of cells 比默认脚本小或相等，但最长路径的级数可能多一级

```

!!! note "ABC 脚本语法随版本变化"
    `-script` 里的命令序列由 ABC 解释，不同版本的 ABC 支持的指令不完全一致。跑不通就先去掉 `-script`，用默认脚本得到基线，再单独试参数——趋势（面积与延迟互斥）不会变。

## 怎么读 stat

| 字段 | 含义 |
| --- | --- |
| `Number of cells` | 实例化的单元总数 |
| `nand2_1` / `inv_1` / `dfxtp_1` | 按单元名分组的小计 |
| `Number of wires` | 网（net）数，含端口与内部连线 |
| `Number of wire bits` | 展平后的位宽总和（总线算多位） |
| `Chip area for module '\and_or'` | 所有单元面积之和 |

**面积单位来自库**：`.lib` 里每个单元的 `area` 字段用的是库自己的单位（sky130 的库以 µm² 计），所以 `Chip area` 只在同一套库内可比，跨库比较没有意义。这也是为什么本书不写「这个电路多大面积」而只写「几个单元」。

## 为什么综合后的网表不能流片

网表只说明「谁连谁」，其余全部缺失：

- **没有位置**：单元只有名字，没有坐标。布局才决定它在硅片上的位置。
- **没有时钟树**：`clk` 是一根理想网，到每个 `dfxtp_1` 的延迟都被当成 0。真实芯片里这条路径要走几十微米金属。
- **连线是理想线**：没有电阻、电容、串扰、天线效应。真实互连的延迟常常超过门延迟。
- **没有 DRC / LVS 信息**：不知道间距、密度、阱和过孔是否合法，因为还没有几何。
- **单元是抽象的**：库单元自己的版图（GDS）还没被摆进来。

所以综合的产物是后端的**输入**，不是芯片。下一部分从[3.1 工艺库、标准单元与 PDK](../backend/08-libs-pdk.md)开始，把这张网表一步步变成几何。

## 网表的两种导出格式

| 输出 | 内容 | 谁吃 | 特点 |
| --- | --- | --- | --- |
| `write_json mapped.json` | JSON | nextpnr、OpenROAD、netlistsvg | 保留模块层次、端口方向、参数与属性，机读友好 |
| `write_blif mapped.blif` | BLIF | ABC、老一代学术工具、部分 FPGA 流程 | 只有 `.model` / `.inputs` / `.outputs` / `.names` / `.subckt`，纯布尔网表，丢属性 |

FPGA 那条路走前者：Yosys 写出 JSON，nextpnr 读进去做布局布线，见[4.2 用 nextpnr 走完一条流程](../fpga/nextpnr/01-nextpnr.md)。ASIC 那条路也走 JSON，OpenROAD 的 `read_json` 直接吃。

综合改写了结构，就必须证明行为没变。下一步：[2.4 形式验证与等价检查](07-formal.md)。

---
title: 工艺库、标准单元与 PDK
description: 标准单元为什么等高、按 site 对齐，Liberty 与 LEF 各自装了什么，sky130 PDK 的目录怎么读，以及同一单元在不同 corner 下延迟为何能差两三倍。
---

# 工艺库、标准单元与 PDK

综合结束时你手上只有一份网表：3 个 `nand2`、1 个 `inv`、1 个 `dfxtp`。它们还是纯名字，没有尺寸、没有延迟、没有管脚位置。让这些名字长出实体的东西，是工艺库（library）与工艺设计套件（PDK，process design kit，晶圆厂交给你的一整套工艺规则、器件模型与单元库）。

这一节不讲算法，只把后端真正读的那几个文件逐个打开：每个文件里装了什么，少了它会缺哪一步。

## 标准单元：把逻辑门做成可拼接的积木

标准单元（standard cell）是预先设计好的逻辑门与触发器。它们不是「随便画的一个 NAND」，而是遵守三条硬约束的积木：

1. **等高**：所有单元的行高（row height）相同，等于若干条布线轨道的间距，所以能并排塞进同一行；
2. **按 site 对齐**：行内被切成等宽的 site（sky130 的 `sc_hd` 是 0.46 µm 一个 site），单元宽度是 site 的整数倍，摆放时只能落在 site 边界上；
3. **pin 落在网格上**：pin 的形状与位置按布线轨道（track）的 pitch 设计，保证布线器能从上方或侧面接到它。

这三条合起来才能让「自动布局布线」成立：工具只需要在行与 site 组成的格子上做选择，不用重新设计几何。

单元名后面的数字是驱动强度（drive strength），不是面积也不是延迟：

| 单元名 | 逻辑功能 | 含义 |
| --- | --- | --- |
| `sky130_fd_sc_hd__nand2_1` | 2 输入 NAND | 最弱驱动，版图最窄 |
| `sky130_fd_sc_hd__nand2_2` | 2 输入 NAND | 驱动约为 `_1` 的两倍，输入电容也更大 |
| `sky130_fd_sc_hd__inv_1` | 反相器 | `inv_2` / `inv_4` 依次更强 |
| `sky130_fd_sc_hd__dfxtp_1` | D 触发器 | `df` 为 D 型，`tp` 指真输出（只有 Q）与上升沿触发 |

`sky130_fd_sc_hd` 里的 `hd` 表示高密度库（high density）；同一 PDK 还有 `hdll`（高密度低漏电）、`hs`（高速度）、`ls`（低速度）等变体，它们的行高与轨道定义相同，所以可以混用。不同 PDK 的命名习惯差别很大，读网表时要以库文档为准。

<figure markdown>
  ![标准单元内部：四个晶体管、两条电源轨与引脚](../assets/figures/libs/libs-01-cell-inside.webp)
  <figcaption markdown="1">一个 NAND2_X1 内部就是四个晶体管加 VDD/VSS 两条轨，引脚位置由版图定死；综合只能选哪个单元、放哪里，改不了里面。</figcaption>
</figure>

- 上半是并联的 PMOS、下半是串联的 NMOS——与非门最经典的结构，功能由工艺厂固化。
- 输出脚 Y 的位置来自单元版图，落在布线网格上，布线器才接得到。
- 所以「换驱动强度」不是改这个单元，而是换一个同功能、不同尺寸的单元（`_1` / `_2` / `_4`）。

## Liberty：单元的「说明书」

Liberty（`.lib`）是给时序与功耗分析用的文本模型。它不含任何几何，只有数字：面积、引脚电容、延迟查找表、约束、功耗。后端所有延迟计算的源头都在这里。
```liberty
cell (sky130_fd_sc_hd__nand2_1) {
  area : 3.7538 ;                        /* 版图面积，µm² */
  cell_leakage_power : 0.0134 ;          /* 静态漏电，nW */
  pin (A) {
    direction : input ;
    capacitance : 0.0021 ;               /* 输入电容，pF */
  }
  pin (Y) {
    direction : output ;
    function : "!(A B)" ;
    max_capacitance : 0.05 ;             /* DRV 上限 */
    timing () {
      related_pin  : "A" ;
      timing_sense : negative_unate ;    /* 输入升，输出降 */
      cell_rise (delay_template_7x7) {
        index_1 ("0.0015, 0.0067, ...") ;   /* 输入转换时间 */
        index_2 ("0.0004, 0.0011, ...") ;   /* 输出负载电容 */
        values  ("0.0341, 0.0402, ...") ;   /* 延迟，ns，双线性插值 */
      }
    }
  }
}

```

上面为节省篇幅删掉了中间行，数值只表示量级；真实 `.lib` 里每个单元有十来个 timing group（每个输入到每个输出一组 rise/fall 表）。

- **NLDM（non-linear delay model，非线性延迟模型：把延迟存成 slew/load 二维表再插值）表是 7×7 的**：行是输入转换时间（input transition），列是输出负载（output load），中间线性插值。这就是「同样一个 NAND，负载重就慢」的量化形式。
- **约束表**在触发器与锁存器上：`rise_constraint` / `fall_constraint` 给出 setup 与 hold 时间，同样是二维表。
- **功耗**分三块：`internal_power`（翻转时内部充放电）、开关功耗（由 pin 电容与翻转率算出，不在 `.lib` 里直接给）、`cell_leakage_power`（静态）。

!!! tip "先看表头，再看数值"
    读一份陌生的 `.lib`，先确认 `index_1` / `index_2` 的量纲（ns 还是 ps、pF 还是 fF）与模板名字（`7x7`、`7x7x7`）。量纲看错，后面所有 slack（时序余量，required 减去 arrival）都会错一个数量级。

## LEF：单元的「外形尺寸」

LEF（Library Exchange Format）只描述几何与工艺规则，不含逻辑功能。它分两类：

- **tech LEF**：整个工艺共享的一份，写金属层与通孔层的名字、最小宽度、最小间距、via 定义、以及 site 与 row 的定义。布线器的 DRC（design rule check，设计规则检查：逐层核对线宽、间距、包围等几何是否可制造）规则主要来自这里。
- **cell LEF**：每个单元的抽象视图（abstract view），只写 `SIZE`（外框）、`PIN`（每个引脚的形状与所在层）、`OBS`（不可布线的阻挡区）。没有晶体管、没有扩散区、没有阱。

布局布线只读 LEF 就够了，原因是它要做的判断都能从抽象视图得到：单元占多大、引脚在哪、哪里不能穿线。GDS 里的版图细节只有在 DRC、LVS（layout versus schematic，版图与原理图一致性检查）与寄生提取这几个环节才需要。抽象视图把仿真级的版图压缩成几十行文本，工具才能在一分钟内摆完几十万个单元。

读进来之后，这些几何在工具里长什么样？以 OpenROAD 的 OpenDB（OpenROAD 的 C++ 设计数据库，布局布线各步共用的一套对象模型）为例：库侧定义形状，设计侧只存坐标与朝向，几何经 master 间接获得。

<figure markdown>
  ![OpenDB：几何对象库与表存储](../assets/figures/libs/libs-06-opendb-objects.webp)
  <figcaption markdown="1">库侧 `dbLib` 定义形状，设计侧 `dbBlock` 只存坐标与朝向，几何经 `dbMaster` 间接获得。</figcaption>
</figure>

- 库侧（`dbLib`）：`dbMaster`（单元类型）→ `dbMTerm`（库引脚）→ `dbMPin`（引脚物理几何）→ `dbBox`（`x1 y1 x2 y2`）或 `dbPolygon`（`getPoints()`）。宏单元的物理存在 = 边界 + `obstruction` + 引脚几何。
- 设计侧（`dbBlock`）：`dbInst` 只存 `location` / `orient` / master 指针，`dbITerm` 是实例引脚连接，`dbNet` 是网络，`dbSBox` 是特殊布线形状（带 `width` 与 `Direction`），`dbWire` 是编码后的布线数据（字节流，读取要配 `Decoder`）。
- 间接的好处：同一个 master 被实例化上千次，几何只存一份；`dbITerm.getMTerm()` 就能取回类型。
- 存储是分页表 `dbTable<>`：每页 128 个对象，表存结构体本体而不是指针；句柄是 32 位 `dbId`（高 7 位页号、低 25 位页内索引），保存再加载后不变，所以跨生命周期引用一律用 `dbId`。

## 后端要用到的七种文件

<figure markdown>
  ![设计数据与库文件的三组划分](../assets/figures/fig-formats.svg)
  <figcaption markdown="1">左边是「你写的/综合出的」设计数据，右边是「PDK 给的」库文件；中间的 .def / .spef / .gds 是后端一路产出的中间与最终结果。看每组文件属于谁产生、谁消费。</figcaption>
</figure>

| 文件 | 内容 | 谁产生 | 谁读取 |
| --- | --- | --- | --- |
| `.v` / `.sv` | 门级网表，单元实例与连接 | 综合 | 布局、STA、LVS |
| `.sdc` | 时钟周期、输入输出延迟、例外路径 | 你（或综合脚本） | STA、CTS、布线优化 |
| `.lib` | 时序/功耗模型（Liberty） | PDK | STA、优化器 |
| `.lef` | 层规则、单元抽象几何 | PDK | 布局、布线 |
| `.def` | 芯片边界、行、单元坐标、引脚、布线结果，即 DEF（design exchange format，布局布线后的几何数据库） | 布局布线工具 | 布线、签核 |
| `.spef` | 提取出的寄生 R/C，即 SPEF（standard parasitic exchange format，把每根网的电阻电容写成文本） | RCX（寄生提取） | 后仿、signoff STA |
| `.gds` | 完整版图几何 | 布线后的导出 | DRC、LVS、tapeout（把最终版图交给晶圆厂流片） |

<figure markdown>
  ![GDS、PDK、LEF 三种文件各有什么](../assets/figures/libs/libs-03-gds-pdk-lef.webp)
  <figcaption markdown="1">三个文件回答三个问题：造出来是什么、能用什么工艺造、模块对外长什么样。</figcaption>
</figure>

- GDSII 是物理版图：多边形、路径、矩形按层组织，含金属层、扩散层、多晶硅、通孔与接触孔。
- PDK 是工艺设计套件：层定义与层映射表、设计规则（线宽/间距/包围/密度）、器件与 SPICE 模型、DRC/LVS 规则。
- LEF 是抽象视图：引脚名称/方向/位置、尺寸与站点、引脚阻塞层，看不到内部走线。

## PDK 目录：sky130 长什么样

开源 PDK `sky130A` 的目录结构几乎是所有 PDK 的通用骨架，只是名字不同：
```text
$PDK_ROOT/sky130A/
├── libs.ref/                    # 按「库」组织：每个库一份 .lib/.lef/.gds
│   ├── sky130_fd_sc_hd/         # 高密度标准单元（本例用的就是这个）
│   ├── sky130_fd_io/            # IO pad 单元
│   └── sky130_fd_sdram/         # SRAM 宏（macro，各版本目录名略有不同）
└── libs.tech/                   # 按「工具」组织：给具体工具吃的规则
    ├── klayout/                 # DRC/LVS 脚本（.lydrc/.lylvs）
    ├── magic/                   # 版图编辑与提取的工艺文件
    ├── netgen/                  # LVS 用的 setup
    └── openroad/                # OpenROAD 的层映射、RC 表、tracks

```

`libs.ref` 回答「有哪些单元」，`libs.tech` 回答「这些单元必须遵守什么规则」。前者是设计资源，后者是工艺规则，两者版本必须配套。

<figure markdown>
  ![SRAM 编译器的六个步骤：从参数到版图与模型](../assets/figures/libs/libs-02-sram-compiler.webp)
  <figcaption markdown="1">SRAM 不是画出来的，是生成出来的：给容量、字长、端口数与工艺库，编译器一次交付阵列、外围电路、版图、网表与时序模型。</figcaption>
</figure>

- 参数配置决定容量、字长、端口数、工艺库与电压域，后面五步全部由它推出。
- 存储单元按工艺选型（6T 双稳态），阵列与译码决定行列排布与字线位线的驱动方式。
- 外围电路（灵敏放大器、预充电、读写控制）与版图装配把阵列包成硬核，上层当 macro 直接例化。

<figure markdown>
  ![为什么要用 RAM 编译器](../assets/figures/libs/libs-04-ram-compiler-why.webp)
  <figcaption markdown="1">手写一个 SRAM 要重新画位单元、译码、预充、灵敏放大与写驱动，改一次参数几乎从头再来，这正是编译器要解决的问题。</figcaption>
</figure>

- 手写四难：从零搭太慢、面积与速度难兼顾、容易踩工艺坑（天线效应、密度不足、CMP 不均——CMP 指 chemical mechanical polishing，化学机械抛光，靠磨料把晶圆表面磨平，金属密度不均就会过磨或欠磨）、改一次参数返工一轮。
- 编译器按深度、位宽、端口数、工艺节点生成网表与版图，DRC/LVS 先过一遍，同一套脚本可重跑、可追溯。
- 产出仍是硬核：时序、功耗与物理验证一样要签核，只是「生成」这一步从手工艺变成了可复用流程。

<figure markdown>
  ![OpenRAM SRAM 的端口组织](../assets/figures/libs/libs-05-sram-architecture.webp)
  <figcaption markdown="1">SRAM 按端口组织：每个端口各有一套地址译码、字线驱动、列选、预充、读出放大与写驱动。</figcaption>
</figure>

- 位单元阵列（多端口位单元）是主体，外围电路全部为它服务。
- 读写端口各有自己的地址通路与 `DIN`/`DOUT`，`#rw` 与 `#r` 决定端口总数。
- 控制逻辑由 `CSe`、`CSb`、`clka`、`WEbw`、`clk` 组合出片选与读写时序。

## corner：同一个单元为什么能差两三倍

工艺角（corner）是「最坏情况」的组合：`tt`（typical-typical）、`ss`（slow-slow）、`ff`（fast-fast），再叠加温度与电压，例如 `ss_100C_1v60`、`ff_n40C_1v95`。名字里的两个字母指 NMOS 与 PMOS 各自偏慢还是偏快。

同一颗 NAND 在 `ss` 与 `ff` 下的延迟可以差两三倍，原因写在饱和电流里：

$$t_{pd} \propto \frac{C_L V_{DD}}{(V_{DD}-V_{th})^{\alpha}},\qquad \alpha \approx 1.3\sim 2$$

慢角把 $V_{DD}$ 降低、把 $V_{th}$ 抬高，分子变小但分母掉得更快（$V_{DD}-V_{th}$ 被减去后更接近零），于是延迟变大；快角反过来。$\alpha$ 由速度饱和效应决定，短沟道器件取小值。

所以 STA（static timing analysis，静态时序分析：不跑激励，只沿路径累加延迟判时序）不会只跑一个角：setup（建立检查，数据要在时钟沿前稳定）要看最慢的 `ss`，hold（保持检查，数据要在时钟沿后继续保持）要看最快的 `ff`，同一个设计必须在多个 corner 下同时通过。这一点在[时钟树综合与时序分析](cts-sta/01-clock.md)里展开。

<figure markdown>
  ![技术能力与后端落点的一一对应](../assets/figures/flow/flow-04-capability-map.webp)
  <figcaption markdown="1">四项技术能力各自落在后端流程的一个位置上：能力与流程是一一对应的。</figcaption>
</figure>

- EDA 算法 → Floorplan → Placement → CTS → Routing，负责把网表变成几何。
- 工艺与器件（PDK）→ 单元库与标准单元；抽象建模（LEF）→ 布局布线接口。
- 验证与签核（DRC、LVS、STA、PEX 即 parasitic extraction，把版图几何换成 RC 的寄生提取）→ Sign-off 与 GDSII 交付。

## 动手看一眼
```bash
# 1. 确认 PDK 装在哪里；应打印出一个含 sky130A 的目录
echo $PDK_ROOT
ls $PDK_ROOT/sky130A/libs.ref/

# 2. 标准单元的 .lib 就放在这里；应看到 tt/ss/ff 等不同 corner 的文件
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/

# 3. 看 nand2_1 的开头几行；应见到 cell (...) 与 area
grep -A3 "cell (sky130_fd_sc_hd__nand2_1)" \
    $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

# 4. 单元抽象视图；应看到 SIZE 与若干 PIN 段
grep -A4 "^MACRO sky130_fd_sc_hd__nand2_1" \
    $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef

# 5. 版本校验；输出应与你读文档时的版本一致，否则数字不可比
openroad -version

```

!!! note "数字随库与版本变化"
    本节不给具体延迟数值，因为同一个单元在 `tt_025C_1v80` 与 `ss_100C_1v60` 下差得很远，不同版本的 sky130 也做过多次修正。你要记住的是**文件结构与字段含义**，数值留给工具打印。

## 下一步

库文件齐了，网表上的每个名字都有了尺寸、延迟和管脚位置。接下来要决定它们各自站在芯片的哪个坐标上——这一步叫布局，也是后端里第一个真正需要优化的环节，见 [3.2 布局规划与布局](09-floorplan-place.md)。

---
title: 用 nextpnr 走完一条流程
description: 从 Yosys 的 JSON 网表与 PCF 约束出发，用 nextpnr-ice40 完成打包、布局与布线，读出时序报告并打包成位流文件。
---

# 用 nextpnr 走完一条流程

上一章讲了 FPGA 内部的 LUT 与互连；这一章把它们跑起来。工具是 nextpnr：它接收 Yosys 写出的 JSON 网表，输出一个描述配置位的 `.asc` 文件。中间三个阶段的日志，正是上一章那些结构在真实工具里的样子。

## 一、nextpnr 的定位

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

## 二、约束文件：iCE40 的 PCF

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

## 三、四行命令跑通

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

## 四、内部三阶段：pack、place、route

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
  <figcaption>跑完一次就可以把日志对回这张图：你看到的每一段 Info 就是图里的一个方框。</figcaption>
</figure>

## 五、读时序报告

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

## 六、看一眼布局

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

## 七、与 OpenROAD 对照

同样的四个阶段，两套工具用的是完全不同的算法与文件格式：

| 阶段 | nextpnr（FPGA） | OpenROAD（ASIC） | 约束语言 |
| --- | --- | --- | --- |
| 输入 | Yosys JSON 网表 | LEF + Liberty + 门级 Verilog 网表 | PCF / LPF / CST vs SDC |
| 布局 | 模拟退火 + 时序驱动代价 | 解析式布局（global placement）+ 合法化（detailed placement） | — |
| 时钟 | 专用全局时钟网络，工具自动分配 | 需要显式做时钟树综合（CTS） | — |
| 布线 | 互连图搜索，导线资源离散且固定 | 全局布线（global route）+ 详细布线（detailed route） | — |
| 输出 | `.asc` → `.bin` 配置位流 | DEF + GDSII 版图 | — |

最值得记住的差异是**时钟**：ASIC 的时钟树是设计出来的，FPGA 的时钟网络是预先造好的。所以 nextpnr 没有 CTS 阶段，也没有 `set_clock_uncertainty` 这类约束。

## 八、这个电路占多少资源

iCE40 HX8K 有 7680 个逻辑单元、32 块 4 kbit BRAM，以及若干 PLL。本书这个 `and_or` 综合后只有两三个 LUT4 加一个触发器，利用率分母是 7680，所以日志里会显示接近 0%。

!!! tip "为什么它几乎不占资源"
    四行 RTL 只描述了一个 5 输入组合函数加一个触发器。5 个输入装不进一个 LUT4，所以至少要两级 LUT，但也就到此为止了；全器件 7680 个逻辑单元意味着这块芯片能装下数千个这样的模块。想知道“真的塞满”是什么样子，可以拿一个 RISC-V 软核的综合报告（比如 picorv32）对照着看资源表和时序报告。

## 下一步

流程跑通了，但你可能还没装齐工具。下一篇 [5.1 环境搭建](../labs/15-setup.md) 把 Yosys、nextpnr、OpenROAD、KLayout 一次装好，并给出一个自检脚本，让你确认自己机器上的版本与本书一致。

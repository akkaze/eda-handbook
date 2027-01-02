---
title: 1.3 工具全景与开源生态
description: 一张任务到工具的对照表，开源工具链的三种获取方式、PDK 里到底有什么，以及开源工具今天能做、勉强能做和不建议做的边界。
---

# 工具全景与开源生态

前三节都在讲流程，这一节讲执行流程的工具。EDA 的工具市场长期由 Synopsys、Cadence、Siemens EDA 三家分割，但过去十年开源一侧补齐了几乎所有关键环节，代价是覆盖面主要停在 130 nm / 180 nm 的数字设计上。读完你应该能为流程里的每个任务点出商用和开源两个候选，知道怎么在半小时内把工具链装起来，也清楚哪些活今天还不该交给开源工具。

## 三条路线，一张工具地图

开源工具不是一堆散件，而是围着三条路线组织的：前端（验证与综合）、后端（物理实现）、FPGA（另一套后端）。图里每个方框都对应一个可执行程序，箭头方向就是数据流方向：

<figure markdown>
  ![开源 EDA 工具地图](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">看三组容器各自的方框数：前端六个方框对应验证与综合的各个环节，后端七个是物理实现，FPGA 四个是一整条替代后端。</figcaption>
</figure>

## 任务对照表

同一件事，两边都有答案，区别在于成熟度和覆盖面。下表按流程顺序列，最后一列给的是「在 130 nm / 180 nm 数字设计上能不能当真用」：

| 任务 | 商用代表 | 开源代表 | 开源成熟度 |
|---|---|---|---|
| RTL 仿真 | VCS / Xcelium / Questa | Icarus Verilog、Verilator | 稳定；Verilator 走「编译成 C++」路线，跑大设计很快 |
| 波形查看 | Verdi / SimVision | GTKWave、Surfer | 稳定 |
| 静态检查（lint） | SpyGlass、Questa Lint | Verilator `--lint-only`、svlint | 可用，规则集不如商用全 |
| 逻辑综合 | Design Compiler / Genus | Yosys | 稳定，数字标准单元流程的主力 |
| 形式验证与等价检查 | VC Formal / JasperGold / Conformal | SymbiYosys、`eqy`、ABC | 可用，适合小到中等规模 |
| 布局规划与布局 | IC Compiler II / Innovus | OpenROAD（含 RePlAce 系解析布局器） | 稳定，小设计上可复现 |
| 时钟树综合 | ICC II / Innovus 的 CTS | TritonCTS | 可用 |
| 静态时序分析 | PrimeTime / Tempus | OpenSTA | 稳定，覆盖常用 SDC 子集 |
| 布线 | IC Compiler II / Innovus（NanoRoute） | FastRoute、TritonRoute | 稳定 |
| DRC / LVS | Calibre / PVS / Pegasus | KLayout、Magic + Netgen | 可用，取决于 PDK 规则文件质量 |
| 寄生提取（RCX） | StarRC / Quantus | OpenROAD 的 RCX 引擎 | 可用，精度与商用有差距 |
| SPICE 仿真（电路级仿真，直接解晶体管方程算波形） | HSPICE / Spectre | ngspice、Xyce | 稳定，适合小规模模拟电路 |
| FPGA 综合 | Synplify、Vivado synthesis | Yosys（`synth_ice40` / `synth_ecp5` 等） | 稳定 |
| FPGA 布局布线 | Vivado / Quartus | nextpnr | 稳定，支持 iCE40、ECP5、Gowin、Nexus 等 |
| 比特流生成 | 厂商工具 | IceStorm、prjtrellis | 稳定 |

!!! tip "工具链选型的一个实用判据"
    判断一条流程是否可复现，不看工具有多新，看它能不能只靠「输入文件 + 工具版本号」重建结果。开源工具在这一点上反而更友好：版本号写进脚本就是全部依赖，没有 license 服务器、没有浮动 license 争抢。

## 三种拿到工具链的方式

| 方式 | 适合 | 代价 |
|---|---|---|
| OSS CAD Suite 预编译包 | 想当天就跑通的人 | 一个压缩包，几百 MB 到 1 GB 量级 |
| OpenROAD-flow-scripts（ORFS） | 想跑完整 RTL-to-GDS | 首次编译耗时长，依赖较多 |
| 发行版包管理器 / 源码编译 | 只缺一两个工具，或要改源码 | 版本可能落后于上游 |

```bash
# 方式一：解开 OSS CAD Suite 后，source 它自带的环境脚本，一次性配好所有工具
source ./oss-cad-suite/environment
yosys -V                 # 形如 "Yosys 0.4x (git sha ...)"，具体版本随发布变化
iverilog -V              # 首行给出 Icarus Verilog version 12.x 之类的版本号
nextpnr-ice40 --version  # 形如 "nextpnr-ice40 0.7 ..."，后半段是 git 描述

# 方式二：发行版包管理器（Debian/Ubuntu 包名如此，其它发行版请查各自仓库）
sudo apt install yosys nextpnr-ice40 iverilog gtkwave

# 方式三：ORFS 仓库同时提供 OpenROAD
openroad -version        # 形如 "OpenROAD v2.x-..."，其中含 git hash
# 预编译包走仓库里的 setup 脚本，本地编译走 build 脚本；参数以该版本 README 为准
```

三条命令能不能都打印出版本号，就决定了环境搭没搭好。本节之后的所有实验都以这套工具为准，所以这里不追求版本最新，只要求**整条链的版本互相兼容**——混装不同来源的工具，最容易出现的现象是「综合能过，布局读了网表就报格式错」。

## PDK 是开源 EDA 的钥匙

工具再全，没有工艺库也跑不出结果。开源设计能跑通，靠的是两套开源 PDK（Process Design Kit，工艺设计套件）：**sky130**（SkyWater 130 nm）和 **gf180mcu**（GlobalFoundries 180 nm MCU 工艺）。PDK 不是一份文档，而是一组描述「这个工艺能做什么」的文件：

| 文件 | 内容 | 谁读它 |
|---|---|---|
| `.lib`（Liberty） | 单元的时序、功耗查表模型 | 综合、静态时序分析 |
| `.lef` | 单元的物理轮廓、引脚几何、可用布线层 | 布局、布线 |
| `tech.lef` | 工艺层定义：金属/通孔宽度、间距、方向 | 布局布线、DRC |
| `.gds` | 单元的真实版图几何 | 版图整合、LVS、流片 |
| DRC / LVS 规则 | Magic 或 KLayout 的规则脚本 | 物理验证 |
| SPICE 模型 | 器件级模型与工艺角（corner，工艺参数取快 / 慢极值时对应的那一组模型） | ngspice 仿真 |

DRC 之所以是流程里最贵的一步，看一条规则的形式就明白了——每条间距规则都是一次成对距离检查：

$$
\text{violation}(A,B) \iff 0 < d(A,B) < s_{min}
$$

单条规则很便宜，但规则有上千条，几何有上百万个，检查还得对每一对可能相邻的图形做。这就是为什么 DRC 要靠扫描线算法和层次化处理，也是为什么先进节点的开源替代格外困难。PDK 的文件结构与各字段含义在 [3.1 工艺库、标准单元与 PDK](../backend/08-libs-pdk.md) 里逐个展开。

## 开源工具的边界

把「开源也能做」当成「什么都能做」是另一种误解。按今天的实际能力分三档：

| 方向 | 结论 | 说明 |
|---|---|---|
| 130 / 180 nm 数字标准单元 RTL-to-GDS | 能做 | Yosys + OpenROAD + sky130/gf180mcu，全流程有可复现的开源参考实现 |
| FPGA（iCE40 / ECP5 / Gowin / Nexus 等） | 能做 | Yosys + nextpnr 是很多教学板卡与开源项目的默认方案 |
| 教学与小批量流片 | 能做 | Tiny Tapeout、OpenLane 这类项目把流程封装成模板，sky130 上有真实流片记录 |
| 模拟 / 混合信号 | 勉强能做 | ngspice + Magic 能画能仿小模块，缺商用级的器件模型覆盖与版图自动化 |
| 签核级 RCX、EM/IR（电迁移与 IR drop，即金属线电流密度与供电电压降两项可靠性检查）、噪声分析 | 勉强能做 | OpenRCX 能提取，精度和工艺角覆盖与商用签核工具仍有差距 |
| DFT（design for test，可测性设计：让芯片内部逻辑能被测试向量覆盖）/ ATPG | 不建议 | 开源侧基本没有可用的扫描链插入与自动测试向量生成实现 |
| 先进节点（< 28 nm） | 不建议 | 没有开源 PDK；规则量级、多重曝光、FinFET（fin field-effect transistor，鳍式晶体管）建模都超出当前开源工具的设计目标 |

!!! warning "别把开源流程的时序数字当成签核结论"
    OpenSTA 读的是同一个 Liberty，算的是同一套 slack 公式，所以在**方法和趋势**上它是可信的；但签核还依赖提取精度、工艺角覆盖、噪声与 OCV（on-chip variation，片上偏差：同一颗芯片不同位置的延迟差异）建模，这些是商用工具的强项。教学和小规模流片用开源数字足够；真要投片，签核那一关仍要过商用工具或代工厂的参考流程。

## 社区与文档入口

工具会更新，文档比教程活得久。下面这些都是真实存在、持续维护的入口：

- **Yosys**：手册与命令参考在 YosysHQ 的文档站，`help <command>` 在交互式 shell 里就能查；配套的形式验证工具是 SymbiYosys。
- **OpenROAD**：项目文档站按 flow 与各引擎分章，`OpenROAD-flow-scripts` 仓库里有可直接跑的 designs。
- **nextpnr**：文档站按目标器件（ice40 / ecp5 / gowin / nexus）分节，每个后端有自己的约束文件格式。
- **OpenLane**：把 OpenROAD 流程封装成配置驱动的模板，适合不想自己写 Makefile 的人。
- **Tiny Tapeout**：面向教学的小面积流片项目，提交的是设计而不是脚本，能看到从 RTL 到 GDS 再到芯片的完整闭环。
- **PDK 仓库**：sky130 与 gf180mcu 的 PDK 都在 GitHub 上公开，规则文件和单元库可以直接读。

## 下一步

到这里，「认识 EDA」这一部分结束：你知道了 EDA 在自动化什么（[1.1](01-what-is-eda.md)）、流程长什么样（[1.2](02-flow-overview.md)）、工具从哪来。下一节进入主线，从最前端开始：[2.1 RTL 与硬件描述语言](../frontend/04-rtl.md)——什么样的 Verilog 才算「可综合」，以及为什么这条界线决定了后面所有阶段能不能跑。

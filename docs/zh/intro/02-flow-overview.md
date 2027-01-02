---
title: 1.2 全流程总览
description: 七个阶段各自的输入、输出文件与典型工具，三条真实的返工回路，以及 WNS/TNS/DRC 这些收敛指标该怎么读。
---

# 全流程总览

上一节说明了 EDA 分成哪三层，这一节把中间那层摊开：从一行 RTL 到一份 GDSII，中间要过七个阶段，每个阶段都吃一个文件、吐一个文件。读完你应该能说出任何一步的输入输出是什么、它卡住时会在哪个报告里留下痕迹，以及为什么流程图上的箭头会往回指。

## 一条主线：七个阶段，仿真单列

数字 IC 的主线是固定的，变的只是每段用什么工具。下表按 OpenROAD-flow-scripts 的文件命名习惯列，你在别处看到的流程大同小异：

| 阶段 | 输入 | 输出文件 | 典型开源工具 | 失败时会怎样 |
|---|---|---|---|---|
| 1. 设计输入（RTL） | 规格、人的意图 | `and_or.v` | 编辑器 + Verilator lint（静态检查：不跑仿真，只按代码形状挑可疑写法） | 不可综合的写法，综合器直接报错 |
| 2. 仿真与验证 | RTL + testbench（测试平台：产生时钟与激励、并检查输出的仿真外壳） | 波形 `.vcd`、日志 | Icarus Verilog、Verilator、GTKWave | 功能不对；波形能看见，但流程走不下去 |
| 3. 逻辑综合 | RTL + `.sdc`（Synopsys design constraints，时序约束文件）+ `.lib` | `1_synth.v`、`.json` | Yosys | 面积超预算，或时序粗估已经不满足 |
| 4. 布局规划与供电 | 网表 + `.lef` + 面积目标 | `2_floorplan.def` | OpenROAD | 利用率过高、宏单元（macro，预先做好的固定尺寸大块，如 SRAM 与模拟 IP）放不下、电源网络不够 |
| 5. 布局 | `2_floorplan.def` | `3_place.def` | OpenROAD | 局部密度爆掉、拥塞，时序开始恶化 |
| 6. 时钟树综合（CTS，clock tree synthesis，把时钟分发到所有触发器并平衡到达时间）与 STA（static timing analysis，静态时序分析：不跑仿真，只按路径算延迟够不够） | `3_place.def` | `4_cts.def`、时序报告 | OpenROAD（TritonCTS）、OpenSTA | setup / hold 违例，skew（时钟偏斜，同一时钟到达不同触发器的时间差）压不下来 |
| 7. 布线 | `4_cts.def` | `5_route.def` | OpenROAD（FastRoute / TritonRoute） | DRC 违例、天线违例、串扰 |
| 8. 签核 | `5_route.def` + `.spef` | `6_final.gds`、签核报告 | OpenSTA、KLayout、Magic + Netgen | DRC / LVS 不过，芯片造出来是废的 |

!!! note "为什么表格是八行，标题却说七个阶段"
    主线是七个阶段（RTL、综合、布局规划与供电、布局、CTS 与 STA、布线、签核），仿真被单独列成第 2 行，因为它是唯一有独立产物、又能整段跳过的节点（代价是拿硅片做 debug）。下面的全流程图上也是同样的数法：七个阶段框，外加一个仿真框和 GDSII 这个终点。你在项目里听到的「七步流程」和这张八行表是同一件事。

## FPGA：同一条前端，另一个后端

把第 3 行之后的阶段换掉，就是 FPGA（field-programmable gate array，可反复烧写的可编程逻辑芯片）的流程。综合之后不再映射到标准单元，而是映射到查找表（LUT，lookup table，用一小块存储实现任意几输入逻辑的组合单元）和触发器，布线则在厂商预定义的互连资源上做，最终产物不是版图而是比特流（bitstream，决定 FPGA 内部互连与逻辑的配置数据）：

<figure markdown>
  ![FPGA 流程](../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">上半段（RTL 与综合）与 ASIC 完全一样，分叉点在工艺映射：一边进标准单元库，一边进 LUT4 + FF + BRAM + DSP。</figcaption>
</figure>

两条路径的差别可以概括成三句：

1. **后端目标不同**：ASIC（application-specific integrated circuit，专用集成电路）要把网表变成几何（矩形、层、通孔），FPGA 要把网表变成配置位。
2. **签核内容不同**：ASIC 有 DRC / LVS / RCX 这些「能不能造」的检查，FPGA 没有；但 FPGA 要检查资源占用和布线可达性。
3. **修改代价不同**：ASIC 改一次要重做掩模，FPGA 改一次是重新下载比特流。这也是为什么原型验证总是先在 FPGA 上跑。

## 文件即契约

每个阶段的产物是下一个阶段的输入，所以**格式就是接口**。理解这一点，比记住工具名有用得多：工具可以换，字节流不能乱。三组格式各管一段：

<figure markdown>
  ![设计数据格式](../assets/figures/fig-formats.svg)
  <figcaption markdown="1">左组是设计数据（RTL、约束、网表），中组是库与 PDK，右组是物理与寄生；综合与布局布线会同时读左组和中组。</figcaption>
</figure>

- **设计数据**：`.v` / `.sv` 是人写的，`.sdc` / `.xdc` 是约束，`.v` / `.blif` / `.json` 是网表——同一个扩展名 `.v` 在前后两端含义不同，一个是 RTL，一个是门级。
- **库**：`.lib`（Liberty）给时序和功耗模型，`.lef`（library exchange format）给单元的物理轮廓和引脚位置。综合只要前者，布局布线两者都要。
- **物理**：`.def`（design exchange format）是布局布线过程中的「版图数据库」，`.spef`（standard parasitic exchange format）是提取出来的寄生 RC，`.gds` 才是最终几何。

!!! warning "最常见的低级错误：文件版本对不上"
    用 A 版本的综合网表配上 B 版本的约束，工具通常不会报错，只会给你一份看起来正常、实际上错的时序报告。每换一次网表，确认约束和库也一起换了——这是排查「数字不对」时的第一件事。

## 为什么流程是个环，不是直线

直线只存在于理想情况。真实项目里，每一步都可能把结果打回上一步，图上那三条红色虚线就是三种最常见的打回：

<figure markdown>
  ![ASIC 全流程与三条返工回路](../assets/figures/fig-flow-asic.svg)
  <figcaption markdown="1">主干是从左到右的一串方框（九个框，仿真单列）；三条红色虚线是返工回路——①② 画在下方、③ 画在上方，编号与下表一一对应。看虚线从哪个框出发、落回哪个框，就知道是哪一步的信息变准了。</figcaption>
</figure>

| 返工回路 | 触发信号 | 通常怎么修 |
|---|---|---|
| ① 综合 ↔ 布局 | 布局后 WNS 突然恶化；综合阶段对线长的估计太乐观 | 回综合改约束或策略，调单元尺寸，必要时改 RTL 结构 |
| ② 布线 ↔ 布局 | 布线器绕不出来，报拥塞或大量 DRC 违例 | 回布局降利用率、给宏单元加 halo（光晕，宏单元周围预留的最小净空，防止线靠太近产生间距违规）、调整引脚与宏单元位置 |
| ③ 签核 ↔ 布局（含 CTS） | 提取真实 RC 后时序明显变差，签核视角比布线内建估计更悲观 | 重做 CTS 或布局，或回头放松/修正约束 |

三条回路有共同点：**都是「信息在后期才变准」造成的**。综合阶段不知道真实线长，布局阶段不知道真实布线拓扑，布线阶段不知道真实寄生参数。所以流程不是「一步步逼近正确」，而是「一步步用更贵、更准的模型替换便宜的估计」，每替换一次，就可能要回头重做。

## 收敛：四个数字决定能不能收工

流程跑到最后不是「完成了」，而是「收敛了」。判断收敛只看几个指标，它们的定义比数值重要（具体数值随工艺库、工具版本、设计而变）：

| 指标 | 定义 | 意义 |
|---|---|---|
| WNS（worst negative slack） | 所有路径中最小（最负）的 slack | 最坏的那条路径差多少 |
| TNS（total negative slack） | 所有违例路径的 slack 之和 | 违例有多少、有多严重 |
| DRC 违例数 | 版图上违反设计规则的几何数量 | 能不能造 |
| 面积 / 利用率 | 单元总面积 ÷ 核心区面积 | 还有没有空间塞缓冲器、走线 |

WNS 和 TNS 的关系值得单独记：WNS 只告诉你最坏的一条，TNS 告诉你一共有多少条在拖后腿。

$$
\text{WNS} = \min_{p \in P} \text{slack}(p),
\qquad
\text{TNS} = \sum_{p \in P,\; \text{slack}(p) < 0} \text{slack}(p)
$$

所以修复顺序通常是：先把 WNS 拉回 0 附近（最坏路径决定频率），再看 TNS 还剩多少（决定成品率与鲁棒性），最后看 DRC 和利用率是否还有余量。

## 一条命令跑完整个流程

开源流程里，上面这些阶段被封装进一个 Makefile，跑一条 `make` 就会依次执行并留下每一阶段的文件：

```bash
# 在 OpenROAD-flow-scripts 仓库根目录执行
make DESIGN_CONFIG=./designs/sky130hd/gcd/config.mk
# 流程按阶段推进，依次在 results/ 下产出：
#   1_synth.v → 2_floorplan.def → 3_place.def → 4_cts.def → 5_route.def → 6_final.gds
# 同时 reports/ 下出现每个阶段的时序与面积报告，logs/ 下是各工具的完整日志

make help
# 列出所有可用目标（单阶段目标、清理、报告等）；参数细节以该版本的 help 与 README 为准
```

第一次跑不建议直接盯屏幕：先让它跑完，然后按 `logs/` 的目录顺序读，就看懂了流程图那条竖线。第四部分会把同一条命令拆成一步步手工调用，讲清每一段的参数从哪来。

这条命令之所以能一口气跑完，是因为 OpenROAD 把这些阶段放进了同一个进程：每个阶段是一个独立的工具实例（`rsz`、`dpl`、`cts`、`grt`、`drt`、`rcx`、`ppl`、`mpl`、`pdn`），但它们共享同一个 `dbDatabase` 对象。

<figure markdown>
  ![OpenROAD：所有工具、一个进程、一个数据库](../assets/figures/flow/openroad-01-single-db.webp)
  <figcaption markdown="1">工具不是独立进程，而是 `OpenRoad` 对象下共享同一 OpenDB 实例的组件。</figcaption>
</figure>

- 上游工具只写 OpenDB、下游工具只从 OpenDB 读，工具之间不直接通信；`make` 在 `results/` 里留下的 `.def` 是给外部工具与留档用的，不是工具间传递的唯一通道。
- `dbDatabase` 是唯一被共享的对象，每个工具类只有一个实例，状态封在实例里，不设全局静态状态。
- 外部输入只有四类：LEF/DEF、Liberty、SDC、Verilog；Tcl 与 Python 通过 SWIG（把 C++ 接口自动包成脚本语言可调用的工具）绑定直接操作数据库。
- OpenDB 的存储是分页表：每页 128 个对象，句柄是 32 位 `dbId`（高 7 位页号、低 25 位页内索引），存盘再加载后 ID 不变。

## 三条推荐路径

这本书按主线组织，但不必按顺序读。按目的挑：

| 你的目的 | 建议路径 | 可以跳过 |
|---|---|---|
| 只想懂概念，不动手 | [1.1](01-what-is-eda.md) → 1.2 → 1.3 → 概念手册 | 所有命令与实验 |
| 想真的跑通一次 | 1.2 → 第五部分的两个实验 → 再回读第二、三部分 | 算法细节 |
| 手上是 FPGA 板子 | 1.1 → 1.2（只看 FPGA 那一段）→ 第四部分 | 后端物理实现全部章节 |

## 下一步

流程里每一步都要有人提供工具，而这些工具长期被三家厂商垄断。下一节 [1.3 工具全景与开源生态](03-ecosystem.md) 给一张任务到工具的对照表，并说清开源那一列今天能覆盖到哪、在哪里还差得远。

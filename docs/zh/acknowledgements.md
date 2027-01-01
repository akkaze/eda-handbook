---
title: 致谢与许可
description: 本书的资料来源、工具许可与图表生成方式。
hide:
  - navigation
  - toc
---

# 致谢与许可

## 本书的来源

本书的正文、图表与示例电路均为原创，写作时参考了以下项目的组织方式与公开资料：

- [OpenROAD](https://github.com/The-OpenROAD-Project/OpenROAD)：后端流程的阶段划分、命令与报告格式；
- [nextpnr](https://github.com/YosysHQ/nextpnr)：FPGA 侧 packing / placement / routing 的术语与用法；
- [reticle](https://github.com/KarpelesLab/reticle)：第 4.3 章「FPGA 布线为什么慢」的对照实现与实测数据来源；
- [Yosys](https://github.com/YosysHQ/yosys) 与 [OpenSTA](https://github.com/parallaxsw/OpenSTA)：综合与时序分析的概念定义，以及 3.3 章里 `Sta` 的组件装配与增量更新；
- [TritonRoute](https://github.com/The-OpenROAD-Project/OpenROAD)：3.4 章详细布线的物理结构、DRV 驱动的迭代闭环；
- [slang](https://github.com/MikePopoloski/slang)：2.1 章前端四层流水线的对照实现；
- RustEDA 中文文档与《用 Lean 重学数学》两个中文技术写作项目：章节节奏、图注风格与站点结构。

工具行为随版本变化。书中涉及具体输出的地方都标了工具版本，若你跑出来的数字不同，以你本地工具的 `--version` 与官方文档为准。

## 工具与许可

本书示例只依赖开源工具，它们的许可如下（以各仓库 LICENSE 文件为准）：

| 工具 | 用途 | 许可 |
| --- | --- | --- |
| [Yosys](https://github.com/YosysHQ/yosys) | 逻辑综合、形式验证前端 | ISC |
| [Icarus Verilog](https://github.com/steveicarus/iverilog) | 事件驱动仿真 | GPL-2.0 |
| [Verilator](https://github.com/verilator/verilator) | 编译型仿真、lint | LGPL-3.0 / Artistic-2.0 |
| [SymbiYosys](https://github.com/YosysHQ/sby) | 形式验证驱动 | ISC |
| [OpenROAD](https://github.com/The-OpenROAD-Project/OpenROAD) | 布局规划、布局、CTS、布线 | Apache-2.0 |
| [OpenSTA](https://github.com/parallaxsw/OpenSTA) | 静态时序分析 | GPL-3.0 |
| [KLayout](https://github.com/KLayout/klayout) | 版图查看、DRC / LVS | GPL-3.0 |
| [Magic](http://opencircuitdesign.com/magic/) | 版图编辑与提取 | 类 BSD |
| [ngspice](https://ngspice.sourceforge.io/) | SPICE 电路仿真 | 类 BSD |
| [nextpnr](https://github.com/YosysHQ/nextpnr) | FPGA 布局布线 | ISC |
| [reticle](https://github.com/KarpelesLab/reticle) | Rust 实现的 VHDL / Verilog 工具链，自带 FPGA 布局布线 | MIT |
| [Project IceStorm](https://github.com/YosysHQ/icestorm) | iCE40 比特流 | ISC |
| [Project Trellis](https://github.com/YosysHQ/prjtrellis) | ECP5 比特流 | ISC |
| [openFPGALoader](https://github.com/trabucayre/openFPGALoader) | 板卡下载 | Apache-2.0 |

工艺库方面，示例使用开源 PDK：

- [SkyWater sky130 PDK](https://github.com/google/skywater-pdk)（Apache-2.0），标准单元库 `sky130_fd_sc_hd`；
- [GlobalFoundries GF180MCU PDK](https://github.com/google/gf180mcu-pdk)（Apache-2.0）。

## 站点自身

- 站点由 [MkDocs](https://www.mkdocs.org/) + [Material for MkDocs](https://squidfunk.github.io/mkdocs-material/)（MIT）构建，双语由 [mkdocs-static-i18n](https://github.com/ultrabug/mkdocs-static-i18n) 提供；
- 所有结构图由 [Typst](https://typst.app/) 绘制：节点图用 [fletcher](https://typst.app/universe/package/fletcher)，波形与包围盒等自由几何用 [CeTZ](https://typst.app/universe/package/cetz)，源文件在仓库 `figures/` 目录，`scripts/build.sh` 负责编译成 SVG；
- 插图配色与组件（卡片、分组框、编号胶囊）集中在 `figures/style.typ`，改一处即可全站统一；
- 正文许可：[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.zh)；代码示例许可：[MIT](https://opensource.org/licenses/MIT)。

发现错误或想补充内容，欢迎在 [GitHub 仓库](https://github.com/akkaze/eda-handbook) 提 issue 或 PR。

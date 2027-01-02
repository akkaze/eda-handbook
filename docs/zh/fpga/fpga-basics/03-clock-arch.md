---
title: "时钟网络与器件描述"
description: "时钟为什么不能走普通布线、BUFG 与全局网络解决什么，以及 .arch 到内存模型这条描述链：一个器件是如何被翻译成工具能读的数据库的。"
---

# 时钟网络与器件描述

前两页讲的是逻辑，这一页讲两块不能随便动的资源：时钟网络，和描述整颗器件的架构数据库。

## 时钟网络与 BUFG

FPGA 的时钟不走普通布线，这是它和 ASIC 时钟树最不一样的地方。

<figure markdown>
  ![为什么要插 BUFG](../../assets/figures/fpga-clock/fpga-clock-06-why-bufg.webp)
  <figcaption markdown="1">同一个时钟源，两种接法：不插 BUFG 时四条分支各走各的 fabric 线，偏斜大、延时长；插入 BUFG 后走全局时钟网络，物理对称，偏斜小。</figcaption>
</figure>

- 下面的判定规则很实用：扇出（fanout，一个信号驱动的输入引脚数）大于 8 就插 BUFG（global clock buffer，全局时钟缓冲器：把时钟送上专用低偏斜网络），目标是 MMCM（mixed-mode clock manager，片上的时钟倍频与移相硬核）/PLL 输入时强制插，而 MMCM 的反馈路径（CLKFBOUT 到 CLKFBIN）不插、保持直连。

<figure markdown>
  ![BUFG：全局时钟缓冲器](../../assets/figures/fpga-clock/fpga-clock-07-bufg.webp)
  <figcaption markdown="1">BUFG 把时钟接入芯片出厂时就布好的全局时钟网络，再由它扇出到成百上千个触发器。</figcaption>
</figure>

- 与普通缓冲器相比，它走的是专用全局网络、物理上对称，所以偏斜由器件结构保证，不是软件算出来的；代价是数量有限（例如 7 系列器件约 32 个），用完无法再分配。

<figure markdown>
  ![缓冲器与 BUFG 的对照](../../assets/figures/fpga-clock/fpga-clock-08-buffer-vs-bufg.webp)
  <figcaption markdown="1">六行说清两者区别</figcaption>
</figure>

- 本质上一个是可以放在任意逻辑位置的普通门电路、一个是位置固定的硬核资源；用途上一个服务数据/地址/复位/任意信号、一个只用于时钟；布线资源、偏斜、数量与典型用法逐行对应——BUFG 用数量与灵活性换取全芯片的低偏斜。

<figure markdown>
  ![代价与边界](../../assets/figures/fpga-clock/fpga-clock-09-cost-limits.webp)
  <figcaption markdown="1">缓冲器不是越多越好：每插一级都贡献自身延迟，得多了反而拖慢路径；BUFG 数量有限，用完无法再分配；不同缓冲器实例之间还有工艺偏差，要由 STA 按实际传播延迟核算。</figcaption>
</figure>

- 下面两张清单给出该插（扇出大于 8、MMCM/PLL 输入、需要覆盖大面积）与不该插（MMCM 反馈路径、扇出小且路径短、普通数据信号）的场景。

## 器件是怎么描述的：从 .arch 到内存模型

前面把 FPGA 拆成 tile、BEL、Pip 看了一遍。工具链同样需要一份「这个器件长什么样」的描述，而且必须是机器可读的。在 reticle 那类实现里，它是一份文本 `.arch`（architecture description，器件架构描述文件）文件，解析后变成 Rust 里的内存模型。

<figure markdown>
  ![`.arch` 文本声明解析成 `src/fpga/device.rs` 中的 Rust 内存模型](../../assets/figures/reticle/reticle-04-arch-to-memory.webp)
  <figcaption markdown="1">一份 `.arch` 描述一个器件。</figcaption>
</figure>

- 一行就是一个 tile 的声明与位图尺寸，例如 `tile logic keyword logic_tile bits 118 40`。
- 解析后进入 Rust 内存模型：`Arch` 顶层容器、`TileType` 蓝图、`BelRole` 角色、`PipDecl` 连接。

文本声明负责「可编辑」，内存模型负责「可消费」，两者一一对应；工具链各阶段真正消费的是后者。

架构级还有两个字段不属于任何单个 tile，它们只说明这份描述覆盖多大的网格、覆盖哪些型号：

<figure markdown>
  ![Arch 结构树，标出 grid 与 parts 的位置](../../assets/figures/reticle/reticle-08-arch-grid-parts.webp)
  <figcaption markdown="1">`grid` 与 `parts` 是架构级元数据：不在 `TileType` 内部，也不直接参与 BEL 或 Pip 的声明，只给 tile_type 的实例化提供空间框架和器件归属。</figcaption>
</figure>

<figure markdown>
  ![14 列 × 18 行的 tile 网格，左上 (0,0)、右下 (13,17)](../../assets/figures/reticle/reticle-09-grid.webp)
  <figcaption markdown="1">`grid 14 18` 就是 14 列 × 18 行，左上角 `(0, 0)`、右下角 `(13, 17)`；它只有两个数字，不含任何逻辑信息。</figcaption>
</figure>

<figure markdown>
  ![`.arch` 里声明多个 part，共用同一份架构描述](../../assets/figures/reticle/reticle-10-parts.webp)
  <figcaption markdown="1">`parts</figcaption>
</figure>

- Vec<String>` 每个型号占一行，如 `part "xc7a35t"`、`part "xc7a50t"`：两个型号共享同一份 fabric（FPGA 里可编程逻辑与布线资源的总称）结构，也就是相同的 tile type 集合与 grid 尺寸。

两者的分工可以并排看：

<figure markdown>
  ![grid 与 parts 的类型、角色与资源关系对照表](../../assets/figures/reticle/reticle-11-grid-vs-parts.webp)
  <figcaption markdown="1">两者角色不同</figcaption>
</figure>

- `grid: (u32, u32)` 是空间边界，决定 tile_types 实例化的坐标范围；`parts: Vec<String>` 是器件清单，不影响资源但决定架构的适用范围。

关键在最后一行：两者都不存放 BEL、Pip，只为逻辑资源提供容器与索引。于是「换一个器件」只是换一份 `.arch`：布局、布线与位流生成都不必为某个器件做特殊修改。

## 下一步

理论到此为止。接下来用 [4.2 用 nextpnr 走完一条流程](../nextpnr/01-nextpnr.md) 把上面这条链在命令行里走一遍：从 JSON 网表到 `.asc`，再到能烧进板子的 `.bin`。

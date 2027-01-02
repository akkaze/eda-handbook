---
title: "nextpnr：读懂输出与 ASIC 对照"
description: "从 nextpnr 的关键路径报告读出最差可达频率、用 GUI 或 SVG 看布局与拥塞，再把四个阶段与 OpenROAD 的 ASIC 流程逐项对照。"
---

# nextpnr：读懂输出与 ASIC 对照

跑通之后要先会读：一份时序报告、一张布局图；读完再和 ASIC 的同一段流程对照，才知道哪些数字可以比、哪些不能。

## 读懂输出

### 读时序报告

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

### 看一眼布局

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

## 和 ASIC 比

同样的四个阶段，两边的资源模型差在哪，以及这条差异如何决定谁更容易「不收敛」。

### 与 OpenROAD 对照

同样的四个阶段，两套工具用的是完全不同的算法与文件格式：

| 阶段 | nextpnr（FPGA） | OpenROAD（开源的 ASIC 布局布线工具） | 约束语言 |
| --- | --- | --- | --- |
| 输入 | Yosys JSON 网表 | LEF + Liberty + 门级 Verilog 网表 | PCF / LPF / CST vs SDC（Synopsys design constraints，标准时序约束格式） |
| 布局 | 模拟退火 + 时序驱动代价 | 解析式布局（global placement）+ 合法化（detailed placement） | — |
| 时钟 | 专用全局时钟网络，工具自动分配 | 需要显式做时钟树综合（CTS） | — |
| 布线 | 互连图搜索，导线资源离散且固定 | 全局布线（global route）+ 详细布线（detailed route） | — |
| 输出 | `.asc` → `.bin` 配置位流 | DEF + GDSII（版图几何交换格式）版图 | — |

最值得记住的差异是**时钟**：ASIC 的时钟树是设计出来的，FPGA 的时钟网络是预先造好的。所以 nextpnr 没有 CTS 阶段，也没有 `set_clock_uncertainty` 这类约束。

### 布局布线：谁做哪一部分

上一节对比的是「工具长什么样」。把镜头拉近到算法内部，会发现两边的骨架几乎重合，真正分叉的只有一件事：资源是从哪来的。

<figure markdown>
  ![布局布线的分工：共用骨架与两条分叉](../../assets/figures/fig-pnr-split.svg)
  <figcaption markdown="1">上面一层是两边共用的求解骨架，下面分成两支：左边只有在已有资源里「选」的自由度，右边连资源本身都要在这一轮「造」出来。</figcaption>
</figure>

- 共用骨架是五件事：网表超图视图（cell / net / pin）、加权线长目标（HPWL 或它的二次型松弛）、A\*（A-star，带启发式估价的最短路搜索）加 history cost 的拥塞协商布线、独立的合法化阶段，以及把 slack（时序余量，required − arrival）折进权重的时序驱动。
- 时序权重的最简形式是 $W(e)=1+\alpha\sum_{p\ni e}c_p^2$，其中 $c_p$ 是归一化到 $[0,1]$ 的 criticality（nextpnr 里叫 `getCriticalities()`），$\alpha$ 取 10 量级。用平方而不是线性，是为了让接近违例的路径拿到压倒性的权重，同时不把全部路径一起抬高。
- FPGA 侧是三个「没有」：没有 sizing、没有 buffer 插入（网表里已有的缓冲器不算，路由器不新造）、没有 CTS；连 DRC（design rule check，设计规则检查）都退化成一条——一根 wire 只能给一个 net。
- 这条退化也是 nextpnr 那几条布线不变量的来源：资源固定且容量为 1，路由器就必须能从「谁占了我想要的 wire」反查出该拆谁，所以架构插件要实现 `getConflictingWireWire()` 这类接口。
- ASIC 侧是三个「可以」：可以换驱动强度、可以插缓冲、可以加金属层，时钟树由 CTS 现场生成。可行域不是给定的，而是工具撑开的——这也是 ASIC 迭代按小时到天计的原因。

把两边摊开成表，共用与专属就一目了然：

| 维度 | 共用（算法同源） | FPGA 专属 | ASIC 专属 |
| --- | --- | --- | --- |
| 单元视图 | cell / net / pin 组成的超图 | 单元是器件原语：LUT、FF、BRAM、DSP | 单元是标准单元与 macro，种类以百千计 |
| 布局目标 | 加权线长加时序权重 | 分配到固定 Bel，是 assignment 问题 | 连续坐标加 row/site 对齐，可同时做 sizing |
| 合法性 | 独立的 legalization 阶段 | `isBelLocationValid()`：离散、有限、架构自定义 | 行内对齐、macro 间距、密度网格 |
| 布线 | A\* 加 history cost 反复 rip-up | 在预置的 wire / pip 图上选路，容量恒为 1 | 全局布线加详细布线，逐层画金属，容量按 track 数 |
| 时钟 | 都要参与时序分析 | 走预置全局网络，skew 由架构给定 | 由 CTS 现场生成，可用 useful skew |
| 物理验证 | 都要求结果可制造 | 隐含在「容量为 1」里 | 独立的 DRC / LVS（layout versus schematic，版图与网表一致性）引擎 |
| 迭代成本 | — | 分钟级，敢反复重跑 | 小时到天级，试错要算钱 |

!!! note "参考项目：RustEDA 的 RustROAD，把「ASIC 三个可以」逐条走了一遍"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) 的物理实现模块 RustROAD 是纯 Rust 的开源 ASIC 后端，正好可以对着上表右列看：宏布局用确定性模拟退火，代价是 $C=\mathrm{HPWL}+w_1\cdot\mathrm{halo}+w_2\cdot\mathrm{overlap}$（halo：光晕，给相邻单元与线预留的最小净空）——和 nextpnr 的 placer 同源；标准单元的全局布局换成 ePlace，把「密度均匀」写成静电场 $\min_q W(q)+\lambda\int(\rho-\rho_{\text{target}})^2$，再合法化到行与槽位；CTS 插时钟缓冲树；resize 与 STA（static timing analysis，静态时序分析）组成违例驱动的闭环，每轮 upsize、插 buffer、改扇出，局部合法化在微秒级，DRV（design rule violation，设计规则违例）清零才交给布线；布线违例拆线重布，另有一个天线外环按 $AR=A_{\text{metal}}/A_{\text{gate}}\le CAR$ 插二极管或跳层。
    值得盯着看的是这些闭环的退出条件——全都是「清零」，不是「跑够 N 轮」。这正是本章「读时序报告」一节里那个 `--timing-allow-fail` 的镜像：FPGA 允许时序不过也先把位流吐出来，ASIC 的闭环不把 DRV 清干净就不往下走。它的文档同时标了边界：全片 detailed routing 尚未签核认证，现阶段是「块内全签核、顶层抽象装配」——所谓「工具能撑开可行域」，撑到哪一层要写清楚。

所以 nextpnr 的 `bindBel` / `bindWire` / `bindPip` 三个动作有共同点：占用的都是**已经存在**的资源。ASIC 工具里没有对应的「占用」，只有「新建」——**FPGA 在造好的迷宫里选路，ASIC 一边选路一边铺迷宫。**

## 下一步

最后一页回到器件本身：资源占用、时钟资源与 MMCM，见 [4.2.4 资源与时钟](04-clocks.md)。

---
title: "从 RTL 到 LUT：时序与选型"
description: "Yosys 把 RTL 变成 LUT 与触发器的三个阶段、延迟为什么由 LUT 级数与互连决定、什么时候必须上 ASIC，以及两类工具在周转时间上的差别。"
---

# 从 RTL 到 LUT：时序与选型

综合到 LUT 之后，剩下的问题都是「快不快、值不值」：延迟由谁决定、什么时候必须上 ASIC、两边的周转时间差在哪一层。

## 从 RTL 到 LUT：三个阶段

FPGA 的综合与 ASIC 同源，只是终点不同。Yosys（开源 HDL 综合器）的 `synth_ice40` 内部大致做三件事：

1. **通用综合**：`proc` / `opt` / `fsm` / `memory` 把 RTL 变成与工艺无关的门级网表，此时还是 `$_AND_`、`$_DFF_P_` 这类通用单元。
2. **工艺映射（technology mapping）**：调用 `abc -lut 4`，把门级网络覆盖成 4 输入查找表。这一步的关键不是“把门换成 LUT”，而是**重新划分逻辑边界**——同一条逻辑可以被切成不同形状的 LUT 树，abc 选的是级数少、连线少的那一种。
3. **打包（packing）**：把能塞进同一个逻辑单元的 LUT 与 FF 合并。LUT 的输出直接进同一个 LC 里的触发器，就不用绕出块外，这是 FPGA 时序里最划算的一次合并。

这四个「落点」不是一条路走到底，而是四条分支：组合逻辑落 LUT 与进位链，触发器落 FF，存储器与乘法器优先匹配硬核。

<figure markdown>
  ![FPGA 映射的四个分支：LUT、FF、BRAM、DSP](../../assets/figures/fpga-basics/fpga-map-01-branches.webp)
  <figcaption markdown="1">组合逻辑落到 LUT 与进位链，存储器与乘法器优先匹配硬核。</figcaption>
</figure>

- `$add` → `techmap` 到门级 → `abc -lut 4` → LUT4 × N 加 CARRY4 进位链。
- `$dff` → `techmap` 到 `$_DFF_` → `abc -dff` → FDRE / FDCE，能并进同一个 CLB。
- `$mem_v2`（如 256×8）→ `memory_collect` → 按「字数 / 位宽 / 效率阈值（`min_efficiency=80%`）」匹配：命中就是 BRAM36 / BRAM18，不命中回退 `memory_map` 成寄存器阵列加 LUT。
- `$mul`（如 16×16）→ `alumacc` → `$macc_v2` → 按位宽 / 流水线 / 符号规则匹配 → DSP48E1 硬核（DSP：digital signal processing block，内建乘法器与累加器）；不满足就退回逻辑实现。
- 最终落到物理资源：CLB（LUT + FF + CARRY）、BRAM 列、DSP 列——硬核推断是参数模式匹配，不满足阈值就回退到逻辑实现。

<figure markdown>
  ![FPGA 流程](../../assets/figures/fig-flow-fpga.svg)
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

## 时序：延迟由 LUT 与互连决定

ASIC 里一条路径的延迟大致是“单元延迟 + 线延迟”；FPGA 里则是“LUT 延迟 + 可编程互连延迟”。可编程互连要经过开关盒与分段导线，电阻电容都比定制金属大得多，因此在 FPGA 的关键路径上，**互连延迟通常占到一半以上**——LUT 本身很快，慢在绕路。这也是 FPGA 频率普遍低于同代 ASIC 的主要原因。

一级同步路径的时间约束仍然是我们熟悉的那条式子：

$$
T_{\text{clk}} \;\ge\; T_{\text{clk2q}} + T_{\text{LUT}} + T_{\text{route}} + T_{\text{setup}}, \qquad f_{\max} = \frac{1}{T_{\min}}
$$

由此得到两个实践结论：

- **$f_{\max}$ 是结果，不是输入**。工具在布局布线完成后测出关键路径，才告诉你这个设计最快能跑多少。
- **你给的频率是约束**。nextpnr（开源 FPGA 布局布线器）的 `--freq 25` 含义是“按 25 MHz 去优化布局布线”，工具会朝这个目标做时序驱动，但最终能不能达到要读报告。

需要说明的是，FPGA 的时钟网络是专用的（全局时钟树），所以时钟偏斜（skew）通常比 ASIC 小且可预测；真正难缠的是数据路径上的互连延迟与拥塞。

## 什么时候选 FPGA，什么时候必须 ASIC

选 FPGA 的典型理由：

- **小批量**：几十到几千片，摊不掉掩模费用；
- **需要现场升级**：设备已经装在客户机房或野外，bug 只能靠远程更新修；
- **原型验证**：先用 FPGA 把系统跑起来，验证架构和软件栈，再决定是否流片；
- **需求还会变**：协议标准没冻结，或者要同时支持多个变种。

必须走 ASIC 的典型理由：

- **大批量**：单位成本与功耗的差距会被产量放大；
- **低功耗**：电池供电、可穿戴、植入式设备，FPGA 的静态功耗无法接受；
- **高频与高集成**：几十 GHz 的 SerDes（serializer/deserializer，高速串行收发器）、模拟混合信号、需要把 CPU 与加速器做在同一 die 上；
- **面积敏感**：同样的逻辑，FPGA 实现要占几十倍面积。

还有一条实际经验：**先用 FPGA 验证，再决定是否流片**。绝大多数成功的 ASIC 项目，第一版功能都是在 FPGA 上跑通的；反过来，直接流片赌架构的项目失败代价极高。

## 快在哪一层：工具时间与周转时间

「FPGA 快」这句话经常被用错层：同一句话可能指工具跑得快，也可能指从想法到能上板的时间短，两者不是一个量级的问题。

<figure markdown>
  ![先问清楚：你说的「快」是哪一种](../../assets/figures/fpga-basics/fpga-speed-01-what-kind.webp)
  <figcaption markdown="1">把「快」拆成两种口径：工具运行时间（一次 P&amp;R 要跑多久）与整体周转时间（从设计定稿到拿到可用结果）。两种口径下 FPGA 与 ASIC 的答案不一样，混着比就会得出互相矛盾的结论。</figcaption>
</figure>

<figure markdown>
  ![纯工具运行时间](../../assets/figures/fpga-basics/fpga-speed-02-tool-runtime.webp)
  <figcaption markdown="1">只比工具运行时间：FPGA 的工具链更快，但 ASIC 的规模上限更高。两条曲线各有一段占优区间，规模越大，结论越偏向 ASIC 一侧。</figcaption>
</figure>

<figure markdown>
  ![整体周转时间](../../assets/figures/fpga-basics/fpga-speed-03-turnaround.webp)
  <figcaption markdown="1">比整体周转时间，FPGA 是绝对优势：没有掩膜、没有流片，改一版就是重跑一遍工具再烧一次板子；ASIC 的周转里还压着制造与封装的时间。</figcaption>
</figure>

<figure markdown>
  ![差异的根源：问题结构与约束维度不同](../../assets/figures/fpga-basics/fpga-speed-04-why-different.webp)
  <figcaption markdown="1">差距来自问题本身，不是工具写得好不好。</figcaption>
</figure>

- FPGA 是在固定的离散资源（LUT、FF、Pip）上做组合优化：搜索空间离散，可以并行。
- ASIC 是在连续几何上做物理优化：要处理面积、间距、时序这些真实的连续约束。

## 下一步

最后一页回到器件本身：时钟为什么必须走专用网络，以及一颗 FPGA 是怎么被描述成数据库的，见 [4.1.3 时钟网络与器件描述](03-clock-arch.md)。

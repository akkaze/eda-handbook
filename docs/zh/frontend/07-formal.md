---
title: 形式验证与等价检查
description: 用 miter 与 SAT 证明综合前后逻辑等价；本节讲 LEC 构造、Yosys 与 eqy 命令、BMC 与 k-归纳及形式的局限。
---

# 形式验证与等价检查

本节解决「凭什么相信综合没有改坏电路」这个问题。读完你应该能说清 miter 的构造、跑通一条 Yosys 等价检查（logical equivalence check，LEC）命令、写一个最小 `.sby` 配置，并知道形式方法在什么情况下会失败或给出假反例。

## 为什么需要 LEC

综合不是翻译，是**改写**：常量传播会删掉整块逻辑，公共子表达式共享会把两条路径合成一条，状态机重编码会换掉寄存器的编码方式，重定时（retiming）甚至会把触发器搬过一级组合逻辑。每一步都声称「行为不变」，但每一步都可能出错——工具自己有 bug，脚本也可能写错约束。

仿真抓不住这类错误：激励只覆盖你想到的场景，而综合的 bug 往往藏在边角。LEC 换一个思路：不问「跑一遍对不对」，而问「**是否存在任何一个输入能让两边输出不同**」。这个问题的答案要么是「不存在」（证明完成），要么是一个具体反例（可以拿去调试）。

<figure markdown>
  ![gold 与 gate](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">左边是 gold（综合前的 RTL），右边是 gate（综合后的网表）。</figcaption>
</figure>

- LEC 要证明的就是这两张图在任意输入序列下输出一致——注意左边是行为描述，右边已经是具体的 nand2 / inv / dff，结构完全不同。

## miter 构造与 SAT

把两个电路的同名输入接在一起，同名输出各接一个 XOR，XOR 的输出或起来当作唯一输出——这个组合结构叫 miter（等价比较电路）。两个电路等价，当且仅当对任意输入 $\vec{x}$ 都有 $\text{miter}(\vec{x}) = 0$；反之，只要找到一组 $\vec{x}$ 使 $\text{miter}(\vec{x}) = 1$，那组输入就是反例。

$$
\text{unsat}\big(\text{miter}(C_{rtl}, C_{net})\big)
\iff \forall \vec{x}:\ \text{miter}(\vec{x}) = 0
\iff C_{rtl} \equiv C_{net}
$$

左边是 SAT 求解器的返回状态：把 miter 翻译成合取范式（CNF），交给 SAT 求解器问「这个公式可满足吗」。`unsat`（不可满足）就意味着不存在满足 $\text{miter}(\vec{x}) = 1$ 的输入，两个电路等价。这一步是**完备**的——不像仿真只走一条路径，SAT 在原理上覆盖了全部 $2^n$ 个输入组合。

对时序电路还要多一层：等价不仅要求当前输出一致，还要求下一状态一致，并且两侧从相同的初始状态出发。这就是为什么工具会先做逐级推平（`equiv_simple`），再把剩下的用归纳法处理（`equiv_induct`）。

## 形式等价 vs 仿真

| 维度 | 仿真 | 形式等价 |
| --- | --- | --- |
| 覆盖 | 只覆盖你给的激励 | 全部输入组合（在给定约束内） |
| 结论 | 「未发现错误」 | 「不存在错误」，或给出反例 |
| 耗时 | 与周期数成正比，可预测 | 与电路复杂度指数相关，可能跑不完 |
| 需要什么 | testbench、参考模型 | 两个网表 + 匹配的端口/状态 |
| 反例 | 波形（可能很难定位） | 具体的输入向量或状态序列 |
| 适合 | 功能验证、协议场景 | 综合/优化/布线前后的等价性 |

两者不是替代关系：仿真验证「设计对不对」，LEC 验证「改写有没有改变设计」。工业流程里 LEC 跑两次——综合后一次、布线后一次。布线只改几何不改逻辑，但没人愿意靠「应该不会错」来签字。

## 用 Yosys 做等价检查

```bash
# gold.v 是综合前的 RTL，gate.v 是综合后的网表，顶层都叫 and_or
yosys -p "read_verilog gold.v; prep -top and_or; design -stash gold; read_verilog gate.v; prep -top and_or; design -stash gate; design -copy-from gold -as gold and_or; design -copy-from gate -as gate and_or; equiv_make gold gate equiv; hierarchy -top equiv; equiv_simple; equiv_induct; equiv_status -assert"
# 期望看到 "Proved N previously unproven $equiv cells" 与
# "Found N $equiv cells ... N are proven and 0 are unproven"，退出码 0
```

几个细节值得记住：

- `prep` 会把 `proc`、`opt`、`flatten` 一起跑，两侧的中间表示才可比；`design -stash` 把当前设计存进命名槽位，`design -copy-from` 再把它取回来，两份设计才能同处一个 design；
- `equiv_make` 构造 miter 并生成 `equiv` 顶层；`equiv_simple` 逐级 SAT 推平，`equiv_induct` 对剩下的做归纳，`equiv_status -assert` 还有未证点就以非零状态退出；
- `equiv_make` 靠**名字**配对两侧的内部信号，所以综合时不能用 `-noattr` 之类把名字全抹掉的选项，否则配不上就得退化成纯 SAT；
- 只想临时验证某个 pass 有没有改行为，可以用 `equiv_opt <pass>`，它自动跑 pass 再比一次。

## eqy：把手工流程包成可回归的报告

`eqy` 是 Yosys 官方的前端，负责分区、匹配与报告：把大设计切成若干子模块分别证，把每个子模块的结果汇总成一张表。项目里通常不手敲上面那一长串，而是写一个配置文件：

```bash
eqy -f and_or.eqy
# 期望最后一行 "Successfully proved designs equivalent"；
# 失败会打印哪个分区、哪个输出不等价
```

`.eqy` 文件里用 `[gold]` 与 `[gate]` 两段分别写 `read_verilog` 与 `prep -top`，再用 `[strategy]` 段选求解策略（`use sat`、`depth`、`partition` 等）。字段名随版本略有变化，以 `eqy --help` 为准。

## SymbiYosys 与 SMT：属性也能证

LEC 证的是「两个电路相等」，形式工具还能证更一般的东西：**属性**（property）。做法是把属性取反，问「存不存在让属性失败的执行轨迹」，再把这个问题交给 SAT / SMT（satisfiability modulo theories，能处理位向量、整数等类型值的可满足性判定）求解器。

最简单的模式是有界模型检查（bounded model checking，BMC）：只搜前 $k$ 拍。

$$\text{BMC}(k)\ \text{passes} \iff \text{no counterexample of length} \le k$$

BMC 通过只说明「$k$ 拍内没问题」，$k$ 之后仍可能出错。k-归纳（k-induction）补上这一步：先证明基础情况（前 $k$ 拍无反例），再证明归纳步（若连续 $k$ 拍都满足属性，则第 $k+1$ 拍也满足）。两步都过，才是对所有长度成立——代价是归纳步常常证不出来。

```ini
# and_or.sby：最小可跑的配置文件
[tasks]
prove                # 任务名，sby 会为它建同名目录

[options]
mode prove           # prove = 基础情况 + 归纳；改成 bmc 就只查前 depth 拍
depth 20             # 只搜 20 拍以内的反例

[engines]
smtbmc               # 把电路交给 SMT 求解器（z3 / boolector / yices 之一）

[script]
read -formal and_or_formal.v   # -formal 打开 formal 模式，assert/assume 才生效
prep -top and_or
```

```bash
sby -f and_or.sby
# 期望 "DONE (SUCCESS ...)"；失败会给出反例轨迹（engine_0/trace*.vcd），
# 可以直接用 gtkwave 打开看第几拍违反了断言
```

## 属性检查示例

```verilog
// and_or 的全部意图：沿上的 q 等于上一个沿采样到的 y
ap_q_follows_y: assert property (@(posedge clk) q == $past(y));
// 形式工具把它变成「是否存在一条输入序列使该式在某一拍为假」的 SAT 问题
```

在仿真器里这条断言只在跑过的时刻检查；在形式工具里它被展开成 $k$ 份（每拍一份），与电路的转移关系一起送进求解器。`unsat` 就是「无反例」，从这个意义上说，形式的断言检查就是 LEC 的推广——miter 只比较两个电路，断言可以描述任意时序性质。

## LEC 失败时怎么查

1. 先分清**真不等价**还是**配对错误**：`equiv_status` 会列出未证点的信号名，如果那些名字是综合器新造的内部信号，问题多半出在 `equiv_make` 的配对，而不是逻辑；
2. 用 `equiv_simple -seq 1` 先在小窗口里找反例，比一上来就跑完整归纳更容易定位到出错的级；
3. 把范围缩到一个子模块——`eqy` 的分区就是在自动做这件事，也能避免一个大 miter 把内存吃光；
4. 如果反例里出现复位没释放、时钟不同步，先看下面那条 warning：把约束补齐再证一次。

## 局限

| 局限 | 表现 | 缓解 |
| --- | --- | --- |
| 状态空间爆炸 | 大核跑几天没结果 | 分区（eqy 的 partition）、先做结构匹配、拆分属性 |
| 初始状态假设 | 两侧复位序列不同 → 假反例 | 显式建模复位；用归纳从「任意等价状态」出发 |
| 黑盒与存储器 | SRAM 模型两边不一致 | 两侧统一黑盒，端口与读写时序对齐 |
| 缺约束 | 真硬件不会出现的输入组合导致反例 | 把环境约束写成 `assume`，先约束再证 |
| 名字丢失 | `equiv_make` 配不上信号，退化成纯 SAT | 综合时保留层次名，或改用 `equiv_struct` |

!!! warning "反例要先怀疑约束，再怀疑设计"
    形式工具给的反例是**真实的**——在它假设的输入范围内。如果反例里出现了复位没释放、时钟不同步、SRAM 读出 X 这类场景，先检查你的 `assume` 和初始状态，而不是立刻去改 RTL。假阳性最常见的来源是约束缺失，不是求解器出错。

到这里，「RTL → 网表」这一段就走完了：代码写对（2.1）、仿真跑通（2.2）、综合成单元（2.3）、并证明综合没改坏（2.4）。下一步这张网表要落到硅片上，从[3.1 工艺库、标准单元与 PDK](../backend/08-libs-pdk.md)开始。

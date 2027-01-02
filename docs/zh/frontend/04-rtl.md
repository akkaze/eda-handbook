---
title: RTL 与硬件描述语言
description: 用「时钟沿之间是组合逻辑、沿上更新寄存器」的模型解释 RTL 为什么能被综合，并讲清可综合子集、阻塞与非阻塞、意外 latch 与复位策略。
---

# RTL 与硬件描述语言

本节要回答一个问题：同样几行 Verilog，为什么有些能变成电路，有些不能。读完你应该能自己判断一段代码是否落在可综合子集里、说清 `<=` 与 `=` 的写法差异从哪来，并用 yosys 的前几个 pass 把 `and_or` 展开成门级结构看清楚。

## RTL 规定了什么

RTL（register transfer level，寄存器传输级）把连续的时间切成一个个时钟周期，只规定两件事：每个时钟沿到来时哪些寄存器取什么新值；两个沿之间，组合逻辑怎样根据当前状态和输入算出这些新值。写成方程就是

$$q^{(n+1)} = f\big(q^{(n)}, x^{(n)}\big)$$

综合器看到这个方程，只需要做两件事：为 $f$ 找一套门，为 $q$ 找一个触发器。这就是「时序逻辑 + 组合逻辑」两分法的来源，也是综合能够成立的全部前提——**结构可以任意改写，只要每个沿上的取值序列不变**。反过来，任何超出这个模型的东西（等待若干纳秒、循环直到条件成立、动态申请内存）都没有硬件对应，综合器只能报错或者直接忽略。

## 三种语言的关系

| 语言 | 标准 | 特点 | 本书用它做什么 |
| --- | --- | --- | --- |
| Verilog-2005 | IEEE 1364-2005 | 语法小、语义贴近门级、所有工具都吃 | 全部示例（含 testbench） |
| SystemVerilog | IEEE 1800-2017 | 增加 `interface`、`struct`、`always_ff`、断言、类与约束随机 | 只在讲断言时借它的 SVA（systemverilog assertions，把时序约定写成属性来检查的断言语法）语法 |
| VHDL | IEEE 1076 | 强类型、语法冗长，欧洲与航天项目常见 | 不涉及；Yosys 需经 ghdl 前端才能读 |

本书只用 Verilog-2005 子集，理由很实际：它是 iverilog、Verilator、Yosys 与商用工具的最小公共交集。你不需要为工具差异分心，也不会把 SystemVerilog 的验证特性（`class`、UVM——universal verification methodology，一套搭验证平台的类库与方法学——、约束随机）误当成可综合的硬件描述。

两种语言最终落到同一份中间表示上，真正的分界不在语法，而在前端交出了什么。reticle 这类从零实现的工具链把它画得很清楚：Verilog 与 VHDL 各自走完词法、语法、语义与细化，汇入同一个设计 IR（intermediate representation，中间表示，前端把源码翻成的一种统一数据结构），仿真、综合与形式验证都从这份 IR 出发。

<figure markdown>
  ![统一设计 IR：前端生产、IR、后端消费](../assets/figures/reticle/reticle-21-frontend-ir.webp)
  <figcaption markdown="1">统一设计 IR：左侧两条前端汇入，右侧是取用它的消费方。</figcaption>
</figure>

- 左侧两条前端都走同一条路：verilog / vhdl 前端各自「词法 → 语法 → 语义 → 细化」，汇入中间的统一设计 IR。
- IR 的中心是 `Design = Module 的 arena`（带可选 top），里面并列八类节点：Net / NetId、Memory / MemoryId、Expr /、Instance / InstanceId、MetainfoId、ProcessId、Cell / CellId，每类各带自己的类型化值。
- 右侧是消费方：sim、synth、formal、timing、fpga、viewer、cache。
- 底注两点：混合语言设计无需特殊处理（你仿真的就是我所综合的）；arena + Copy id 让克隆、序列化、差分比较都便宜，也是增量编译的基础。

所以本书只讲 Verilog-2005，并不妨碍你读 VHDL 代码：两者在一个前端之后是同一种东西。

reticle 是自研工具链的写法；工业级 SystemVerilog 前端（如 slang）把同一条路切成四层，每往下一层只多知道一点。

<figure markdown>
  ![slang 的四层前端流水线](../assets/figures/frontend/slang-01-layers.webp)
  <figcaption markdown="1">依赖方向向下、使用方向向上：`SourceManager` 是所有阶段共用的内存底座。</figcaption>
</figure>

- **Text 层**：`SourceManager` 持有全部源文本，其它阶段只拿 `SourceBuffer` / `BufferID` 与 `string_view`，不复制字符串。
- **Parsing 层**：`Lexer → Preprocessor → Parser → SyntaxTree`，独立可用；formatter、linter、refactor 这类纯语法工具到这一层就够了。
- **Elaboration 层**：`Compilation` 把语法树补成语义（`addSyntaxTree` / `getRoot`，持有 `RootSymbol` 与 `BumpAllocator`），需要类型信息的代码生成停在这里。
- **Analysis 层**：`AnalysisManager` 做 dataflow / driver / assertion 等完整静态分析，必须在符号表 freeze 之后才能建。
- `DiagnosticEngine` 是全流程唯一的全局耦合点：四层共用一套诊断出口，报错的位置与编号口径一致。

## 可综合子集

综合器不是编译器，它不会「执行」你的代码，只会把你写下的结构翻译成门。所以判断标准不是「语法对不对」，而是「这段描述有没有对应的硬件」。

| 写法 | 可综合 | 综合成什么 |
| --- | --- | --- |
| `assign y = a & b;` | 是 | 组合逻辑（连线 + 门） |
| `always @(*)` 配 `if` / `case` | 是 | 组合逻辑，条件分支变成 mux（多路选择器，按选择信号从几路输入里挑一路） |
| `always @(posedge clk)` 配 `<=` | 是 | 触发器（DFF，D flip-flop，每个时钟沿采样并保持一位） |
| 位选 `a[3:0]`、拼接 `{a, b}`、复制 `{4{a}}` | 是 | 连线重排，不产生逻辑 |
| `parameter` / `localparam` | 是 | 编译期常量，elaborate 阶段就展开 |
| `for` 循环（边界是常量） | 是 | 展开成并行的多份硬件 |
| `#10` 延时 | 否 | 被丢弃；综合没有时间概念 |
| `initial` | 通常否 | ASIC 综合忽略；FPGA 上可用于寄存器初值 |
| `$display` / `$monitor` / `$finish` | 否 | 仿真语句，没有硬件对应 |
| `while` / `forever` / `repeat`（非常量） | 否 | 无法展开成有限硬件 |
| `real` / `shortreal` / 动态数组 / 队列 | 否 | 无硬件模型 |
| `casex` / `===` 与 `!==` | 慎用 | X（仿真里的未知值，既非 0 也非 1）比较在硅片上没有语义 |

!!! warning "能仿真不等于能综合"
    一份代码在 iverilog 里跑出漂亮波形，完全可能一行都综合不出来。反过来，综合通过的网表也可能因为时序或 X 传播在硅片上失效。写 RTL 时心里要有两个模型，别指望工具替你守边界。

## 阻塞与非阻塞：同一沿采样的语义

`=` 是阻塞赋值（blocking assignment）：语句按书写顺序立刻生效，就是软件里的赋值。`<=` 是非阻塞赋值（non-blocking assignment）：先把所有右值按「沿之前」的值算好，等这一时间步末尾再统一写回。

```verilog
// 反例：用阻塞赋值"交换"两个寄存器
always @(posedge clk) begin
    a = b;   // a 立刻变成 b 的旧值
    b = a;   // 这里的 a 已经是新的了，b 拿回自己
end
// 结果 a 与 b 都等于原来的 b，交换没有发生

// 正确写法：右侧全部取沿前值，沿后一起更新
always @(posedge clk) begin
    a <= b;
    b <= a;
end
```

第二条写法之所以对，是因为非阻塞赋值模拟的正是真实触发器的行为：所有 D 端在同一时刻被采样，所有 Q 端在采样结束后一起变化。因此约定是硬性的——**时序逻辑一律 `<=`，组合逻辑一律 `=`**。在同一个 `always` 块里混用两者，仿真结果与综合结果很容易不一致，而这种不一致只会在流片后暴露。

## latch 是怎么意外产生的

组合 `always` 块里，如果某条路径没有给输出赋值，综合器为了「保持上一拍的值」只能推断出一个锁存器（latch）。

```verilog
// 想写一个带使能的与门，却综合出了一个 latch
always @(*) begin
    if (en)
        y = d;      // en == 0 时 y 没有赋值 → 只能「保持」
end                 // 保持 = 电平敏感的 latch，不是触发器

// 两种修法
always @(*) begin
    y = 1'b0;       // 修法一：开头给默认值，后面的分支只做覆盖
    if (en) y = d;
end
```

Yosys 在 `proc` 阶段会打印 `Latch inferred for signal ...`，这就是它替你报警。latch 在 ASIC 里不是不能用，但它电平敏感、时序分析要按最坏路径算、DFT 里通常不可测，绝大多数项目直接禁掉。

## 复位策略

| 策略 | 写法 | 综合结果 | 优点 | 代价 |
| --- | --- | --- | --- | --- |
| 异步复位 | `always @(posedge clk or negedge rst_n)` | DFF 带异步复位端（`dfrtp` 一类的单元） | 上电即复位，不依赖时钟 | 复位释放要同步，否则亚稳态（metastability，触发器在采样窗口里遇到跳变，输出长时间停在中间电平）；复位树也要做时序约束 |
| 同步复位 | `always @(posedge clk) if (!rst_n) q <= 1'b0;` | 复位并入 D 端数据通路，多一个 mux | 释放天然与时钟对齐，STA 简单 | 多一级 mux，面积与延迟都略增；没时钟就复位不了 |
| 无复位 | `always @(posedge clk) q <= y;` | 纯 `dfxtp` | 面积最小、布线最省 | 上电值不确定，只能靠第一个有效周期覆盖 |

`and_or` 用的是第三种：它只是一个数据通路的中间级，清零由外部逻辑负责。真实设计里通常混用——控制通路用异步复位、数据通路不复位，这是一个需要在架构阶段就定下来的决定。

## 逐行读 and_or

```verilog
module and_or (
    input  wire a, b, c, d, clk,
    output reg  q
);
    wire y = (a & b) | (~c & d);
    always @(posedge clk) q <= y;
endmodule
```

- `input wire a, b, c, d, clk`：端口就是引脚。`wire` 是网线类型，只能被驱动，不能存值。
- `output reg q`：`reg` 只表示「这个信号会在过程块里被赋值」，**不代表它一定综合成寄存器**。写成 `always @(*)` 它就是个组合结果。
- `wire y = (a & b) | (~c & d);`：连续赋值，等价于一句「y 永远等于这个表达式」。里面有 2 个与、1 个非、1 个或，这就是组合逻辑的全部内容。
- `always @(posedge clk) q <= y;`：只在上升沿动作，而且用非阻塞，所以它是一个标准的 D 触发器。

<figure markdown>
  ![从 RTL 到门级网表](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">左框是 RTL，右框是工艺映射后的门级网表。数一数：3 个 nand2、1 个 inv、1 个 dff；注意 y 在网表里被拆成几条中间连线——结构被改写了，行为没有。</figcaption>
</figure>

映射之后，这个设计在原理图层面长这样：

<figure markdown>
  ![门级网表的实际连线](../assets/figures/fig-gate-netlist.svg)
  <figcaption markdown="1">a、b 进第一个 nand2 得到 n1；c 先过 inv 再与 d 进第二个 nand2 得到 n2；n1 与 n2 进第三个 nand2 得到 y，y 在时钟沿被 dfxtp 收进 q。</figcaption>
</figure>

- 三个 nand2 加一个 inv 就是 $(a\&b)\mid(\sim c\&d)$ 的完整实现，中间那两根线 n1、n2 在原 RTL 里根本不存在。

## 常见坑清单

- **组合环**：`assign a = ~a;` 或两个 `always @(*)` 互相依赖。综合器会报 loop，仿真则是零延时振荡。
- **多驱动**：同一个 `wire` 被两条 `assign` 驱动，综合成线与或直接报错。一个信号只能有一个驱动源。
- **位宽不匹配与隐式截断**：`wire [7:0] s = a + b;` 里 8 位加法会产生 9 位结果，最高位被静默丢掉。Verilator 的 `WIDTH` 警告就是抓这个。
- **X 传播**：未初始化寄存器、越界位选、`case` 没写 `default` 都会带来 X。X 在仿真里看得见，在硅片上不存在，所以「仿真有 X 但结果对」是最危险的信号。
- **未初始化寄存器**：ASIC 上电后触发器值随机，任何依赖初值的逻辑都必须先复位。
- **跨时钟域**：两个时钟域之间直接连一根线，综合能过、仿真能过，硅片上随机出错。跨时钟域要同步器，见[3.3 时钟树综合与时序分析](../backend/cts-sta/01-clock.md)。

## 用工具确认这段代码是什么

```bash
# 1) 语法编译：iverilog 直接吃 Verilog-2005，无输出即通过
iverilog -g2012 -o and_or.vvp and_or.v      # 生成 and_or.vvp，此时还没仿真

# 2) 前端展开：把 always 块拆成 yosys 内部单元
yosys -p "read_verilog and_or.v; \
          hierarchy -check -top and_or; \
          proc; \
          opt; \
          stat"
# read_verilog            解析成 RTLIL（yosys 的内部中间表示）
# hierarchy -check -top   展开层次、检查端口方向冲突、指定顶层
# proc                    把 always 块转成 $mux / $dff / $dlatch 等单元
# opt                     常量传播、死代码消除、合并等价信号
# stat                    打印统计；此刻还没做工艺映射，
#                         所以看到的是 $ 开头的内部单元，不是 nand2_1
```

`stat` 里出现 `$_AND_`、`$mux`、`$dff` 这一族名字是正常的——它们是 Yosys 的内部单元，工艺映射之后才会换成 `sky130_fd_sc_hd` 的真实单元名。下一节我们先让它跑起来，看波形。

下一步：[2.2 仿真与验证](05-simulation.md)。

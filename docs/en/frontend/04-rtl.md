---
title: RTL and Hardware Description Languages
description: Why "combinational logic between edges, registers updated on edges" makes synthesis possible, plus the synthesizable subset, blocking versus non-blocking, inferred latches, and reset styles.
---

# RTL and Hardware Description Languages

This section answers one question: given the same few lines of Verilog, why do some become a circuit and others become nothing at all. When you finish, you should be able to tell whether a piece of code is synthesizable, explain where the `<=` versus `=` convention comes from, and expand `and_or` into gates with the first few yosys passes.

## What RTL actually specifies

RTL (register transfer level) cuts continuous time into clock cycles and specifies exactly two things: which registers take which new values on each clock edge, and how the combinational logic between edges computes those values from the current state and the inputs. As an equation:

$$q^{(n+1)} = f\big(q^{(n)}, x^{(n)}\big)$$

Given this equation, a synthesizer only has to do two things: find a set of gates for $f$, and find a flip-flop for $q$. That is the origin of the "sequential plus combinational" split, and it is the entire premise that makes synthesis work — **the structure may be rewritten arbitrarily, as long as the value sequence at every edge stays the same**. Anything outside this model (wait ten nanoseconds, loop until a condition holds, allocate memory) has no hardware counterpart, so the synthesizer either errors out or silently ignores it.

## How the three languages relate

| Language | Standard | Character | Used here for |
| --- | --- | --- | --- |
| Verilog-2005 | IEEE 1364-2005 | Small syntax, semantics close to the gate level, read by every tool | Every example, testbenches included |
| SystemVerilog | IEEE 1800-2017 | Adds `interface`, `struct`, `always_ff`, assertions, classes, constrained random | Only its SVA (SystemVerilog assertions: writing timing contracts as properties to be checked) syntax, in the assertion section |
| VHDL | IEEE 1076 | Strongly typed, verbose, common in Europe and aerospace | Not used; Yosys needs the ghdl frontend to read it |

The handbook stays inside a Verilog-2005 subset for a practical reason: it is the smallest common intersection of iverilog, Verilator, Yosys, and the commercial tools. You do not have to fight tool differences, and you will not mistake SystemVerilog verification features (`class`, UVM — universal verification methodology, a class library and method for building testbenches — constrained random) for synthesizable hardware.

Both languages end up in the same intermediate representation: the real dividing line is not syntax but what the front end hands over. Toolchains written from scratch, such as reticle, draw it plainly — the verilog and vhdl front ends each run lexing, parsing, semantics, and elaboration, then merge into one design IR (intermediate representation, the single data structure the front end lowers source into), and simulation, synthesis, and formal verification all start from it.

<figure markdown>
  ![The unified design IR: front-end production, the IR, back-end consumption](../assets/figures/reticle/reticle-21-frontend-ir.webp)
  <figcaption markdown="1">The unified design IR: the two front ends feed it, and the consumers read it.</figcaption>
</figure>

- On the left both front ends take the same road — the verilog and vhdl front ends each run "lexing → parsing → semantics → elaboration" and merge into the unified design IR in the middle.
- The IR is centred on `Design = an arena of Modules` (with an optional top), holding eight parallel node kinds: Net / NetId, Memory / MemoryId, Expr /, Instance / InstanceId, MetainfoId, ProcessId, Cell / CellId, each with its own typed values.
- On the right sit the consumers: sim, synth, formal, timing, fpga, viewer, cache.
- The footnotes make two points: mixed-language designs need no special handling (what you simulate is what I synthesise), and arena plus Copy-id makes cloning, serialising, and diff comparison cheap — the basis for incremental compilation.

So sticking to Verilog-2005 does not stop you from reading VHDL: past one front end, the two are the same thing.

reticle is how a from-scratch toolchain writes it; an industrial SystemVerilog front end such as slang cuts the same road into four layers, each knowing only a little more than the one below.

<figure markdown>
  ![The four-layer slang front-end pipeline](../assets/figures/frontend/slang-01-layers.webp)
  <figcaption markdown="1">Dependencies point down, use points up: `SourceManager` is the in-memory base every stage shares.</figcaption>
</figure>

- **Text layer**: `SourceManager` owns all source text; other stages only take a `SourceBuffer` / `BufferID` and a `string_view`, so strings are never copied.
- **Parsing layer**: `Lexer → Preprocessor → Parser → SyntaxTree`, usable on its own; pure syntax tooling such as formatters, linters, and refactorers stops here.
- **Elaboration layer**: `Compilation` adds semantics to the tree (`addSyntaxTree` / `getRoot`, owning `RootSymbol` and the `BumpAllocator`); code generation that needs type information ends here.
- **Analysis layer**: `AnalysisManager` runs full static analysis (dataflow, drivers, assertions) and can only be built after the symbol table is frozen.
- `DiagnosticEngine` is the only global coupling point: all four layers share one diagnostic sink, so message locations and codes stay consistent.

## The synthesizable subset

A synthesizer is not a compiler. It does not "run" your code; it translates the structure you wrote into gates. So the test is not "is the syntax legal" but "does this description have a hardware counterpart".

| Construct | Synthesizable | Becomes |
| --- | --- | --- |
| `assign y = a & b;` | Yes | Combinational logic (nets and gates) |
| `always @(*)` with `if` / `case` | Yes | Combinational logic, branches become muxes (multiplexers that pick one of several inputs) |
| `always @(posedge clk)` with `<=` | Yes | Flip-flops (DFF, D flip-flop: samples and holds one bit per clock edge) |
| Bit selects `a[3:0]`, concatenation `{a, b}`, replication `{4{a}}` | Yes | Wire re-routing, no logic |
| `parameter` / `localparam` | Yes | Compile-time constants, resolved during elaboration |
| `for` loop with constant bounds | Yes | Unrolled into parallel hardware |
| `#10` delays | No | Dropped; synthesis has no notion of time |
| `initial` | Usually no | Ignored by ASIC synthesis; may set register power-up values on FPGAs |
| `$display` / `$monitor` / `$finish` | No | Simulation statements with no hardware counterpart |
| `while` / `forever` / non-constant `repeat` | No | Cannot be unrolled into finite hardware |
| `real` / `shortreal` / dynamic arrays / queues | No | No hardware model |
| `casex` / `===` and `!==` | Use with care | X (the simulator's unknown value, neither 0 nor 1) comparisons have no meaning in silicon |

!!! warning "\"Simulates\" does not mean \"synthesizes\""
    Code that produces beautiful waveforms in iverilog may synthesize to nothing at all. Conversely, a netlist that synthesizes cleanly can still fail in silicon because of timing or X propagation. Keep both models in your head while writing RTL; do not expect the tool to guard the boundary for you.

## Blocking and non-blocking: sampling on one edge

`=` is a blocking assignment: statements take effect immediately, in the order written, exactly like software. `<=` is a non-blocking assignment: every right-hand side is evaluated with the values from *before* the edge, and all left-hand sides are updated together at the end of the time step.

```verilog
// Counterexample: "swapping" two registers with blocking assignments
always @(posedge clk) begin
    a = b;   // a becomes the old value of b right now
    b = a;   // a has already changed, so b gets itself back
end
// Result: both a and b end up equal to the old b. No swap happened.

// Correct version: right-hand sides use pre-edge values, updates happen together
always @(posedge clk) begin
    a <= b;
    b <= a;
end
```

The second version is correct because non-blocking assignment models what a real flip-flop does: all D inputs are sampled at the same instant, and all Q outputs change together afterwards. Hence the hard rule: **use `<=` in sequential logic and `=` in combinational logic**. Mixing the two inside one `always` block easily produces a simulation that disagrees with synthesis, and that disagreement only shows up after tapeout.

## How a latch appears by accident

Inside a combinational `always` block, any path that does not assign the output forces the synthesizer to "hold the previous value", which it can only implement with a latch.

```verilog
// Intended: an AND gate with an enable. Synthesized: a latch.
always @(*) begin
    if (en)
        y = d;      // when en == 0 nothing assigns y, so y must "hold"
end                 // hold means a level-sensitive latch, not a flip-flop

// Two fixes
always @(*) begin
    y = 1'b0;       // fix 1: assign a default first, branches only override
    if (en) y = d;
end
```

Yosys reports this during `proc` with `Latch inferred for signal ...`. Latches are not forbidden in ASICs, but they are level-sensitive, must be timed along their worst-case path, and are usually untestable in DFT, so most projects ban them outright.

## Reset styles

| Style | Code | Synthesis result | Upside | Cost |
| --- | --- | --- | --- | --- |
| Asynchronous | `always @(posedge clk or negedge rst_n)` | DFF with an async reset pin (`dfrtp` family) | Resets at power-up without a clock | Reset release must be synchronized or you get metastability (a flip-flop sampling a changing input and hovering at an intermediate level); the reset tree needs its own timing constraints |
| Synchronous | `always @(posedge clk) if (!rst_n) q <= 1'b0;` | Reset folded into the D path, one extra mux | Release is inherently clock-aligned, simple STA | One more mux, slightly more area and delay; cannot reset without a clock |
| None | `always @(posedge clk) q <= y;` | Plain `dfxtp` | Smallest area, easiest routing | Undefined power-up value, relies on the first valid cycle to overwrite |

`and_or` uses the third style: it is a mid-pipeline datapath stage, and clearing is somebody else's job. Real designs mix the styles — async reset on the control path, no reset on the datapath — and that decision belongs in the architecture phase, not in the RTL review.

## Reading and_or line by line

```verilog
module and_or (
    input  wire a, b, c, d, clk,
    output reg  q
);
    wire y = (a & b) | (~c & d);
    always @(posedge clk) q <= y;
endmodule
```

- `input wire a, b, c, d, clk`: ports are pins. `wire` is a net type: it can be driven but cannot store a value.
- `output reg q`: `reg` only means "assigned inside a procedural block". **It does not mean the signal becomes a register.** With `always @(*)` the same declaration yields combinational logic.
- `wire y = (a & b) | (~c & d);`: a continuous assignment, read as "y always equals this expression". Two ANDs, one inverter, one OR — that is the whole combinational content.
- `always @(posedge clk) q <= y;`: acts only on the rising edge and uses non-blocking assignment, so it is a textbook D flip-flop.

<figure markdown>
  ![From RTL to a gate-level netlist](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">Left box is RTL, right box is the netlist after technology mapping. Count them: three nand2, one inv, one dff. Note that y is split into several intermediate nets — the structure was rewritten, the behaviour was not.</figcaption>
</figure>

At the schematic level, that mapping looks like this:

<figure markdown>
  ![The gate-level netlist, wired up](../assets/figures/fig-gate-netlist.svg)
  <figcaption markdown="1">`a` and `b` enter the first nand2 to give `n1`; `c` passes through an inverter and joins `d` in the second nand2 to give `n2`; `n1` and `n2` enter the third nand2 to give `y`, which the dfxtp captures as `q` on the clock edge.</figcaption>
</figure>

- Three nand2 gates plus one inverter is the whole implementation of $(a\&b)\mid(\sim c\&d)$ — and the two middle nets `n1`, `n2` do not exist anywhere in the RTL.

## Common pitfalls

- **Combinational loop**: `assign a = ~a;`, or two `always @(*)` blocks that depend on each other. Synthesis reports a loop; simulation gives a zero-delay oscillation.
- **Multiple drivers**: one `wire` driven by two `assign` statements. Synthesis either errors out or invents a wired-AND. Every signal gets exactly one driver.
- **Width mismatch and silent truncation**: in `wire [7:0] s = a + b;` the 8-bit add produces 9 bits and the top bit is dropped without a word. Verilator's `WIDTH` warning exists for this.
- **X propagation**: uninitialized registers, out-of-range bit selects, `case` without `default`. X is visible in simulation and does not exist in silicon, so "the waveform has X but the result is right" is the most dangerous signal there is.
- **Uninitialized registers**: flip-flops power up to arbitrary values in an ASIC, so anything that depends on an initial value must be reset first.
- **Clock domain crossing**: a bare wire between two clock domains passes synthesis, passes simulation, and fails randomly in silicon. It needs a synchronizer; see [3.3 Clock Trees and Timing Analysis](../backend/cts-sta/01-clock.md).

## Confirming what the code is with tools

```bash
# 1) Syntax compile: iverilog reads Verilog-2005 directly, no output means it passed
iverilog -g2012 -o and_or.vvp and_or.v      # produces and_or.vvp; nothing simulated yet

# 2) Front-end elaboration: turn the always block into yosys cells
yosys -p "read_verilog and_or.v; \
          hierarchy -check -top and_or; \
          proc; \
          opt; \
          stat"
# read_verilog            parses into RTLIL, yosys's internal representation
# hierarchy -check -top   expands hierarchy, checks port directions, sets the top
# proc                    converts always blocks into $mux / $dff / $dlatch cells
# opt                     constant propagation, dead code removal, signal merging
# stat                    prints statistics; no technology mapping has run yet,
#                         so you see $-prefixed internal cells, not nand2_1
```

Seeing `$_AND_`, `$mux`, and `$dff` in `stat` output is expected: those are Yosys internal cells, and only technology mapping replaces them with real `sky130_fd_sc_hd` cell names. Next we make it run and look at waveforms.

Next: [2.2 Simulation and Verification](05-simulation.md).

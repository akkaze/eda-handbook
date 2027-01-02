---
title: 1.1 What Is EDA
description: What EDA actually automates — its three layers and their artifacts, why the work cannot be done by hand, the algorithm families inside, and three common myths.
---

# What Is EDA

EDA (Electronic Design Automation) is often used as a synonym for "the software that draws layouts", but the real scope is much wider: from the few lines of Verilog (a hardware description language that writes a circuit's connectivity and timing as code) you type into an editor to the mask data a fab's lithography machine needs, every step along the way is EDA doing work. This section answers three questions: what EDA automates, why none of this can be done by hand, and which families of problems it is really made of. When you finish, you should be able to look at any step in a flow and say which layer it belongs to and which number will expose it when it fails.

## A one-sentence definition

EDA is software that turns design intent into two things: **manufacturable geometry** (layout, mask data) and **verifiable models** (a netlist — the flat list of which cells exist and what connects to what — plus timing, power, parasitics). The first ends at GDSII (geometry data stream format, the layout handoff a fab turns into masks); the second runs the whole way through. Split by artifact, the story has three layers:

| Layer | What happens | Main artifacts | What failure looks like |
|---|---|---|---|
| Design entry and verification | Write RTL (register transfer level, describing what registers hold each cycle and how the logic between them computes the next values), simulate, write assertions, prove properties | `.v` / `.sv`, waveforms, counterexamples | Wrong function, failing assertions |
| Implementation | Synthesize to a gate-level netlist, then place and route | `.json` / `.v` netlist, `.def`, `.gds` | Timing not converging, congestion, DRC (design rule check — whether the geometry meets the process's minimum size and spacing) violations |
| Signoff and manufacturing interface | DRC / LVS (layout versus schematic, checking the layout against the schematic) / RCX (parasitic RC extraction, which signoff timing reads), export mask data | `.spef`, signoff reports, GDSII | Silicon comes back broken |

The boundary between layers is whether **the artifact can be read directly by the next layer**. That boundary reappears throughout the handbook; [1.2 The whole flow at a glance](02-flow-overview.md) states it as "files are contracts".

## Why you cannot draw it by hand

The tempting intuition is "a layout is just a pile of rectangles, why not draw it in a graphics editor". Three things go out of range at the same time — scale, rules, and coupling:

| Dimension | Pen and paper | Layout editor (rectangles by hand) | Automated flow |
|---|---|---|---|
| Scale | Tens of transistors | Thousands of standard cells (pre-drawn, fixed-height gates placed like blocks) | $10^{8}$ to $10^{12}$ transistors |
| Rule checking | Eyeballing | Patched up by tools afterwards | Thousands of DRC rules, each holding over all geometry |
| Timing | Uncomputable | Uncomputable | Hundreds of thousands of paths, each meeting setup / hold (the windows before and after a clock edge in which data must stay stable) |
| Cost of one change | Redraw | Nudge hundreds of cells | Re-run one `make` |
| Reproducibility | Impossible | Depends on who drew it | Same input and same tool version give the same result |

The real watershed is not "many", it is "coupled". Moving one cell changes wirelength; wirelength changes delay; delay violates a path; fixing the path inserts buffers; buffers take area and can create congestion. A human optimizes one variable at a time; the flow has to manage tens of thousands simultaneously. Everything eventually converges to a single inequality:

$$
\text{slack} = T_{clk} - \left(t_{cq} + t_{logic,max} + t_{setup} + t_{skew}\right)
$$

Change any term on the right and the left must be recomputed — and those terms fight each other. That is where the re-work loops come from.

## Three families of problems in disguise

Treated as a black box, every stage looks mysterious. Opened up, most of the work solves one of three families: **optimization** (area, timing, power, congestion), **verification** (equivalence, rules, assertions), and **data structures and algorithms** (graphs, geometry, SAT — Boolean satisfiability — linear programming). A single stage usually mixes all three:

| Stage | Mathematical form | Typical algorithm or engine |
|---|---|---|
| Logic synthesis | Boolean minimization + graph covering | AIG (and-inverter graph: two-input ANDs plus inversion marks on the edges), SAT sweeping, technology mapping |
| Formal verification | Satisfiability | SAT / SMT (satisfiability modulo theories, satisfiability over bit-vectors and integers) / IC3 (PDR, a SAT-based algorithm that iteratively builds an inductive invariant) |
| Placement | Constrained nonlinear optimization | Analytical placement (quadratic, electrostatic) + legalization |
| Routing | Shortest paths + Steiner trees + resource assignment | Maze routing, integer linear programming |
| Static timing analysis | Longest path in a DAG (directed acyclic graph) | Topological-order traversal + incremental update |
| DRC / LVS | Computational geometry + graph isomorphism | Scanline, interval trees, subgraph matching |

!!! tip "Which row of this table matters to you"
    If you only want to run the flow, skip the whole table. But the day you need to change tool behavior — tuning a placer, swapping a timing engine — identify which row your problem lives in first; it is far faster than reading the manual cover to cover. A slow placement run is usually not the timing engine's fault, it is legalization failing over and over.

The three families run interleaved inside a tool: the placer calls the timing engine on every move, and the timing engine walks the graph every time it reads a netlist. So "front end" and "back end" are divisions of **files**, not of algorithms.

## Where the compiler analogy holds, and where it breaks

If you come from software, borrow the compiler skeleton to understand the flow:

- Verilog → netlist ≈ high-level language → assembly: both lower human intent into atomic machine operations.
- Synthesis ≈ optimization passes: constant propagation, dead code elimination, common subexpression elimination — even the names match.
- Placement ≈ register allocation and data layout: both decide who sits near whom.
- Routing ≈ instruction scheduling: both assign channels and ordering under limited resources.

The boundaries of the analogy matter just as much:

1. **Physical constraints are hard.** A compiler has no notion of a variable being slow because it is far away; hardware does — delay grows with wirelength and RC, and area is real floor space. The objective is no longer "fewer instructions" but several conflicting physical quantities.
2. **Concurrency semantics.** All `always` blocks take effect simultaneously. The sequential-execution assumption of a compiler does not hold, which is why verification needs cycle-accurate simulation and equivalence checking instead of "run it and look at the output".
3. **Global coupling.** Timing constraints span the whole chip; a change at one end propagates to the far end. Local optimization in a compiler is usually safe; local edits in place and route routinely break something else.

## Three myths worth killing early

**Myth one: EDA means simulation.** Simulation is one activity in the design-entry-and-verification layer, and it only proves the input patterns you happened to try. Synthesis, placement, routing, and signoff do no simulation at all — they optimize and check rules. Whether a chip can be manufactured has nothing to do with how pretty the waveform looks.

**Myth two: synthesis is a one-shot "compile".** Synthesis is constrained optimization. The same RTL with different goals (area first, frequency first, different library) yields different netlists, and two runs can differ because heuristic search order differs. That is why equivalence checking exists: prove "netlist = RTL" formally instead of diffing two outputs.

**Myth three: open-source tools are toys.** Icarus Verilog, Verilator, Yosys, OpenROAD, and KLayout together take a 130 nm / 180 nm digital design from RTL to GDS on their own, and the sky130 and gf180mcu open PDKs (process design kits — the foundry's set of libraries and rule files) carry real, repeated tapeout records. Their weakness is not "does it run" but advanced nodes, analog/mixed-signal, and signoff accuracy — [1.3 Tools and the open-source ecosystem](03-ecosystem.md) draws that line item by item.

## Six turning points

| When | What happened | What it changed |
|---|---|---|
| 1970s | Mead–Conway design-rule methodology | Turned "is it drawn correctly" into mechanically checkable rules, paving the way for automation |
| 1980s | Logic synthesis matured; Berkeley tools (ESPRESSO, Magic, and friends) appeared | Netlists began to be generated by tools instead of hand translation |
| 1990s | Commercial place and route matured | Million-gate designs became feasible; the flow froze into stages |
| 2012 | Yosys released | The first readable, modifiable open-source synthesizer |
| 2018 | OpenROAD project started | Open back end; RTL-to-GDS could be fully open source |
| 2020 | sky130 PDK released | A free process library; the open flow could finally reach GDSII |

The result of that timeline is the tool map you can reproduce on your own machine today:

<figure markdown>
  ![Open-source EDA tool map](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">Three containers are three routes: front end for verification and synthesis, back end for physical implementation, FPGA for a different back end; boxes inside each container follow data flow order.</figcaption>
</figure>

The quickest way to check whether you have the toolchain is to synthesize a small circuit:

```bash
# Save the four-line circuit used throughout the handbook
cat > and_or.v <<'EOF'
module and_or (input wire a, b, c, d, clk, output reg q);
    wire y = (a & b) | (~c & d);
    always @(posedge clk) q <= y;
endmodule
EOF

# Synthesize only, then print the size with stat
yosys -p "read_verilog and_or.v; synth -top and_or; stat"
# The trailing "Number of cells:" is non-zero; the exact number varies with Yosys version and library
```

Those few lines from `stat` are the first evidence of design intent becoming an executable circuit. Every later stage only changes this netlist's placement and attributes, never its function.

## Next

This section gave you the map, not the route. Read [1.2 The whole flow at a glance](02-flow-overview.md) next: the input and output files of each stage, where designs usually get stuck, and why the flow is drawn as a loop rather than a straight line.

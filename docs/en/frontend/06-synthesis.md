---
title: Logic Synthesis
description: Elaborate, optimize, then map onto a cell library; walk the Yosys pass sequence, AIG-based NAND-NAND mapping, SDC constraints, the area-delay trade-off, and why a netlist cannot be taped out.
---

# Logic Synthesis

This section answers "how does RTL become gates". When you finish, you should be able to run a Yosys synthesis flow by hand, explain what each pass does, read a `stat` report, and know how far the netlist still is from a chip.

## The three steps

Stripped down, synthesis is three steps, and every synthesizer (Yosys, Design Compiler, Genus) walks the same road:

1. **Elaborate**: read the RTL, expand the module hierarchy, substitute `parameter`s, unroll `generate` blocks, and end up with a flat intermediate form containing only primitive cells. After this step there are no "modules" left, only nets and cells.
2. **Technology-independent optimization**: constant propagation, dead code elimination, common subexpression sharing, state recoding, and optional arithmetic restructuring (`a*3` into `a<<1 + a`). This step sees only Boolean logic and has never heard of a cell called `nand2_1`.
3. **Technology mapping**: map the logic structure onto cells that actually exist in the library (`.lib`). The same function may have seven or eight implementations (`and2`, `nand2`, `oai21`, …), and area, delay, and drive strength decide which one wins.

The critical constraint is that step three must not change the behaviour that steps one and two established. A synthesizer constantly alternates between rewriting structure and preserving equivalence, and the equivalence half is signed off by [2.4 Formal Verification and LEC](07-formal.md).

Yosys maps those three steps onto pass groups: cheap optimizations that run often, coarse-grained structure recognition, and memory and mapping — all passing through one RTLIL (Yosys's internal intermediate representation, read and written by every pass).

<figure markdown>
  ![Yosys's core passes and RTLIL](../assets/figures/frontend/yosys-02-rtlil-core.webp)
  <figcaption markdown="1">Every pass reads and writes the same RTLIL, with no private intermediate format.</figcaption>
</figure>

- **Cheap optimization (runs often)**: `opt_expr` folds constants and simplifies muxes, `opt_merge` merges identical cells, `opt_clean` removes leftovers.
- **Coarse structure recognition**: `alumacc` extracts ALUs (arithmetic logic units) and MACCs (multiply-accumulate units), resource sharing lets mutually exclusive operations reuse one unit, and `fsm_extract` recognises state machines (FSMs — finite state machines encoded in a few registers).
- **Memory**: `memory_collect` merges ports and `memory_map` expands the array into flops and logic, iterating between the two.
- **Mapping and logic optimization**: `techmap` does template replacement, `abc` / `abc9` do the fine-grained optimization and mapping.
- The division of labour in one line: Yosys owns the framework, the scheduling, coarse-grained synthesis, and template mapping; fine-grained Boolean optimization goes to ABC.

<figure markdown>
  ![A gate-level netlist: cell instances, ports, and the nets between them](../assets/figures/netlist/netlist-01-gate-level.webp)
  <figcaption markdown="1">After synthesis only three things remain — instances (U2, FF1), ports, and the nets that join their ports; the delays are not in the netlist, they are in the cell library.</figcaption>
</figure>

- An instance means "this standard cell appears here once": U2 is an OR gate, FF1 a flip-flop, and the same cell type can appear many times.
- Ports are inputs (A, B, CLK), outputs (Y) and internal nodes; a net is one electrical connection, and n1 and n2 are two different nets.
- The netlist states connectivity only, no geometry and no delay; the same netlist against a different library yields a different frequency.

## Where the synthesizer sits in the toolchain

There is another layer outside the three steps: synthesis is not a standalone program but one consumer of the intermediate representation the front end produced. reticle's code layering makes that plain — the input layer feeds the front-end layer, both languages merge at the IR layer, and simulation, synthesis, formal verification, and the back end all sit above it.

<figure markdown>
  ![The reticle code architecture](../assets/figures/reticle/reticle-28-code-architecture.webp)
  <figcaption markdown="1">The reticle code architecture in four layers, from language inputs down to the back end.</figcaption>
</figure>

- The input layer takes Verilog-2005 / SystemVerilog and VHDL-2008; the front-end layer does lexing, parsing, semantics, and elaboration, lowering both languages into one unified IR.
- The IR layer is the structural hub — design model, verifier, readable IDs, and text format, with simulation, synthesis, and formal verification all starting from it.
- Below that it splits into a simulation path (event-driven 4-state, VCD/FST output, a Rust co-simulation API) and a synthesis/implementation path (flip-flop, memory, and FSM inference, AIG logic optimisation, LUT/cell mapping, post-synthesis equivalence checking, with back-end targets for FPGA place-and-route and ASIC Liberty/LEF/DEF/STA, plus X-Ray/Apicula bitstreams).
- Formal verification is listed separately with bounded model checking, k-induction, and equivalence checking; the footer lists the cross-cutting support: IP integration, tooling (LSP, build cache, HTML schematic viewer), the C ABI, and WebAssembly.

Four faces sit side by side on that same IR, and synthesis is only one of them:

<figure markdown>
  ![Four tool faces: synthesis, formal, timing, and IP integration](../assets/figures/reticle/reticle-22-frontend-toolchain.webp)
  <figcaption markdown="1">Four cards for the four tool faces built on that IR: synth, formal, timing, and IP integration.</figcaption>
</figure>

- synth in three steps: behavioural lowering rewrites processes and continuous assignments into a combinational network and lowers arithmetic units to gates; an optimization loop of Fsm inference → Merge → ConstFold → WReduce → FFopt → Dce produces an AIG; technology mapping takes the AIG to a LUT or primitive netlist, then a miter (an XOR of each matching output, ORed into one signal) plus simulation verifies the mapping. formal uses an in-house CDCL (conflict-driven clause learning) SAT core with bit-blasting (expanding bit-vector operations into pure Boolean clauses) to CNF (conjunctive normal form, the solver's input format), bounded model checking with k-induction, and equivalence checking, with traces exported as VCD. timing has sta (arrival and required times, ClockSpec, TimingOptions, ClockMode) and cdc (walk back to the clock source, find domain crossings, decide whether they are protected by synchronisers).
- IP integration offers manifest, resolve (dependency graph and version choice, emitting `reticle.lock`), bus, interconnect, and the interface macro.

That also explains why this handbook puts formal verification right next to synthesis: both consume the same thing — one rewrites it, the other proves the rewrite equivalent.
## The Yosys flow by hand
```bash
# Point at the sky130 high-density cell library (the exact path depends on how your PDK
# is installed; in the SkyWater PDK it usually lives under libs.ref/sky130_fd_sc_hd/lib/)
export PDK=/opt/pdk/sky130A
LIB=$PDK/sky130_fd_sc_hd__tt_025C_1v80.lib

# One pipeline end to end; the table below explains each segment
yosys -p "read_verilog and_or.v; hierarchy -check -top and_or; proc; flatten; opt; techmap; opt; abc -liberty $LIB; stat; write_verilog mapped.v"
# Expect stat to show three nand2_1, one inv_1, one dfxtp_1 (counts vary by library and version)
# mapped.v now contains only sky130_fd_sc_hd__* cells, with no assign and no always left

```

Putting that sequence in a `synth.ys` file and running `yosys -s synth.ys` gives the same result; the `synth` script itself is just a wrapper around this pipeline. Running passes by hand lets you stop anywhere and inspect the intermediate result.

| Pass | What it does | If you skip it |
| --- | --- | --- |
| `read_verilog` | Parses into RTLIL | — |
| `hierarchy -check` | Expands hierarchy, checks port direction conflicts, sets the top | Later passes do not know what to operate on when several tops exist |
| `proc` | Turns `always` into mux / dff / latch | Optimizations cannot see through procedural blocks |
| `flatten` | Inlines submodules | Cross-hierarchy constant propagation fails and optimization turns conservative |
| `opt` | Constant propagation, dead code, signal merging | Inflated area, redundant mapped cells |
| `techmap` | Breaks word-level cells into gate-level internal cells | `abc` does not get a form it accepts |
| `abc` | Logic optimization plus technology mapping | The netlist has no real cell names and the back end will not read it |
| `write_verilog` | Exports the netlist | Nothing to hand to the next stage |

Yosys's `synth` script is a wrapper around this sequence, plus targeted passes for memories, FSMs, sharing, and arithmetic. Running passes by hand is not meant to replace `synth`; it lets you **stop anywhere and inspect the intermediate result**.

Drawn as a picture, the pipeline looks like this: every pass reads and writes the same RTLIL, and the "macros" in the figure only schedule a handful of sub-passes.

<figure markdown>
  ![Yosys: algorithmic building blocks and script scheduling](../assets/figures/frontend/yosys-01-passes.webp)
  <figcaption markdown="1">Every pass reads and writes the same RTLIL; macro commands only schedule sub-passes.</figcaption>
</figure>

- The front end runs `AST → RTLIL` (AST is the abstract syntax tree produced by parsing) exactly once
- RTLIL's five object kinds are `Module` / `Cell` / `Wire` / `SigSpec` / `Process`, and every later pass reads and writes those, so stages join seamlessly.
- The main trunk: `hierarchy → proc → opt → memory → fsm → alumacc / sharing → techmap → abc / abc9 → opt_clean → write_verilog` (or `write_json` / EDIF).
- Four macros each own a group: `opt` (`opt_expr` / `opt_merge` / `opt_clean`), `memory` (`memory_collect` plus `memory_map`, or direct BRAM (block RAM, a hardened memory block) inference), `fsm` (`fsm_extract` / `fsm_optimize` / `fsm_recode`), and mapping (`techmap` plus `abc` / `abc9`).
- `abc` versus `abc9`: the former covers AIGs using cell delay models, the latter adds timing awareness for DFFs, combinational boxes, and multi-clock designs.

## AIG and technology mapping

Cell libraries contain no `or` gate. That is not an accident: CMOS inversion makes NAND and NOR cheaper than AND and OR, so libraries only ship inverting cells. The internal representation (AIG, and-inverter graph) therefore allows exactly two things: two-input AND nodes and inversion markers on the edges.

$$\mathrm{OR}(x,y) = \lnot(\lnot x \cdot \lnot y)$$

An OR is two inverted inputs into one AND with the output inverted, and on a library cell that is a single `nand2`: `nand2(x,y)` already contains the output inversion, so $\lnot(\lnot x \cdot \lnot y)$ lands as one `nand2_1` stage.

<figure markdown>
  ![AIG to library cell](../assets/figures/fig-aig-mapping.svg)
  <figcaption markdown="1">Watch three things: OR is first split into AND plus inversion; the inversion occupies no cell, it is only a marker on an edge; and it lands as one nand2_1 stage — which is how a library containing only NANDs still implements arbitrary logic.</figcaption>
</figure>

The `(a & b) | (~c & d)` in `and_or` is a textbook AND-OR shape, and it maps naturally to NAND-NAND: three `nand2_1` plus one `inv_1`, one level shallower than building "two ANDs and an OR" out of inverting cells.

## The mapping chain: from RTLIL to physical cells

`techmap` and `abc` are not two isolated steps but one five-link chain, and ASIC and FPGA split at the fourth.

<figure markdown>
  ![Yosys's mapping chain: from RTLIL to physical cells](../assets/figures/frontend/yosys-03-map-chain.webp)
  <figcaption markdown="1">techmap does coarse-to-fine template replacement; ABC does fine-to-technology covering.</figcaption>
</figure>

- **① Coarse RTLIL cells**: `$add` (an 8-bit adder), `$mux` (2:1 mux), `$dff` (8-bit register), `$mem_v2` (256×8 memory).
- **② `techmap` template matching**: `$add` unfolds into a carry chain (`$_AND_` + `$_XOR_` + `$_MUX_`), `$mux` becomes `$_MUX_`, `$dff` becomes `$_DFF_P_`.
- **③ Internal single-bit gate library**: `$_AND_` / `$_XOR_` / `$_MUX_` / `$_NOT_`, `$_DFF_P_` / `$_DFFE_PP_`, and composite gates such as `$_AOI3_` / `$_OAI3_`.
- **④ ABC / ABC9 fine-grained mapping**: `abc -liberty` lands ASIC standard cells, `abc -lut 4` lands 4-input lookup tables.
- **⑤ Physical target**: ASIC gets `NAND2_X1` / `DFF_X1` / `AOI21_X2`, FPGA gets LUT4 / FDRE / CARRY4 / BRAM / DSP (hardened multiply-accumulate blocks); memories take a separate branch through `memory_map` or BRAM inference.

`techmap` deserves a closer look: it is deterministic rule matching, with no heuristic search involved.

<figure markdown>
  ![techmap: rule matching and replacement](../assets/figures/frontend/yosys-04-techmap.webp)
  <figcaption markdown="1">A mapping rule is just Verilog, and `techmap_celltype` says which internal cell it matches.</figcaption>
</figure>

- Rules live in `techmap.v`, describe in Verilog what the replacement looks like, and the attribute `(* techmap_celltype = $add *)` says which cell type they match.
- The flow: scan every Cell in the RTLIL → find the rule matching its cell type → bind parameters such as `WIDTH` / `A_WIDTH` / `B_WIDTH` from the original cell → expand the rule's logic into new internal cells.
- In the example one `Cell: $add` (`WIDTH=8`, ports `A[7:0]`, `B[7:0]`, `Y[7:0]`) becomes eight `$_XOR_`, eight `$_AND_`, and the carry connections.
- Rules are extensible: write your own mapping file and run `techmap -map my.v` to map internal cells onto your own primitives.

On the ASIC side the last hop is `abc -liberty`:

<figure markdown>
  ![The ASIC branch: abc -liberty and the standard-cell library](../assets/figures/frontend/yosys-05-asic-branch.webp)
  <figcaption markdown="1">The internal single-bit gate library goes through AIG rewriting and technology mapping onto Liberty cells.</figcaption>
</figure>

- The input is the internal single-bit gate library (`$_AND_` / `$_OR_` / `$_MUX_` / `$_DFF_P_` / `$_AOI3_` …).
- `abc -liberty` does two things: AIG rewriting and balancing (Boolean optimization), then a covering search in the library that trades area against delay.
- The output is Liberty standard cells (`NAND2_X1` / `NOR2_X1` / `MUX2_X1` / `DFF_X1` / `AOI21_X1` …), which `write_verilog` turns into the gate-level netlist.
- `abc9` adds timing awareness and maps DFFs, combinational boxes, and multi-clock designs better.

A four-bit adder walks the chain, and the same logic shows up in four representations:

<figure markdown>
  ![A four-bit adder netlist walking the Yosys mapping chain](../assets/figures/frontend/yosys-06-adder-case.webp)
  <figcaption markdown="1">Behavioural description → coarse RTLIL cells → single-bit internal gates → standard-cell netlist.</figcaption>
</figure>

- The Verilog behaviour is one statement: `assign {cout, sum} = a + b + cin;` (four bits wide).
- In RTLIL only one `$add` cell remains (`width 4`, `A` / `B` / `Y` four bits each); the structure is not expanded.
- After `techmap` come single-bit internal gates: `$_XOR_` / `$_AND_` / `$_MUX_` wiring the carry chain, and the coarse structure is gone.
- After `abc -liberty` comes the standard-cell netlist: `XOR2_X1`, `AND2_X1`, `MUX2_X1`, `AOI21_X1`, `DFF_X1`, ready for the back end.
- Both tools read and write the same RTLIL: techmap does deterministic coarse-to-fine replacement, abc does fine-to-technology covering.

## Synthesis takes more than RTL

Given only RTL, a synthesizer has no idea what "fast" means. The full input set is three things:

- **RTL**: the function;
- **Cell library (.lib)**: which cells exist, how large each is, how fast, how strong its output drive is;
- **Timing constraints (.sdc)**: how fast the clock is, where inputs come from, and how much time the outputs must leave for the next stage.
```tcl
# The minimal constraint set for and_or; without it the tool must assume "any speed is fine"
create_clock -name clk -period 10 [get_ports clk]        # 100 MHz; period is the only ruler for timing
set_input_delay  -clock clk 2.0 [get_ports {a b c d}]   # upstream logic already used 2 ns
set_output_delay -clock clk 2.0 [get_ports q]           # downstream needs 2 ns; we cannot take the whole period
set_driving_cell -lib_cell inv_1 [get_ports {a b c d}]  # what drives the inputs decides input slew
set_load 0.01 [get_ports q]                             # how much capacitance hangs off the output

```

Those numbers are **constraints**, not measurements; real values depend on the process and the design. `create_clock` plus the two delays set the timing budget: combinational logic gets $10 - 2 - 2 = 6$ ns.

<figure markdown>
  ![A hierarchical netlist: a top module instantiating submodules and wiring their ports](../assets/figures/netlist/netlist-02-hierarchy.webp)
  <figcaption markdown="1">The top level does two things — instantiate the submodules, then wire their ports together; that module boundary disappears once the design is flattened.</figcaption>
</figure>

- Inside a module only its own ports (clk, rst, d, q) are visible; w1 and w2 belong to the level above.
- Instance names u_a and u_b let one module definition appear many times — the basis of hierarchical reuse.
- Flattening leaves a single-level instance-and-net table, which is where synthesis and timing analysis normally work.

## The area, delay, power triangle

All three cannot be optimal at once, for physical reasons: a bigger gate is faster but costs area and dynamic power; fewer logic levels is faster but usually needs more parallel cells; lower switching activity saves power but requires an architectural change that synthesis cannot make.

`abc`'s script selection is the knob for this trade-off:

| Goal | How | Cost |
| --- | --- | --- |
| Area first | `abc -liberty $LIB -script '+strash;dch,-f'` (extra balancing to reduce node count) | More levels of logic, longer paths |
| Delay first | `abc -liberty $LIB -D` with a target delay in ns (maps along critical path cost) | Larger and more cells, area grows |
| Default | `abc -liberty $LIB` (Yosys's built-in script, a compromise) | Optimal at neither end |
```bash
# Area first: same function, fewer cells
# Quote the -script value, otherwise yosys treats the ; inside it as its own separator
yosys -p "read_verilog and_or.v; synth -top and_or; abc -liberty $LIB -script '+strash;dch,-f'; stat"
# Expect Number of cells to be smaller than or equal to the default script,
# possibly at the price of one extra level on the critical path

```

!!! note "ABC script syntax changes between versions"
    The command sequence inside `-script` is interpreted by ABC, and not every ABC release supports the same instructions. If it fails, drop `-script`, get a baseline with the default script, then try parameters one at a time. The trend (area and delay trade against each other) does not change.

## Reading stat

| Field | Meaning |
| --- | --- |
| `Number of cells` | Total number of instantiated cells |
| `nand2_1` / `inv_1` / `dfxtp_1` | Subtotal per cell name |
| `Number of wires` | Number of nets, including ports and internal wires |
| `Number of wire bits` | Total bit width after flattening (a bus counts as several bits) |
| `Chip area for module '\and_or'` | Sum of the areas of all cells |

**The area unit comes from the library**: each cell's `area` field in the `.lib` uses the library's own unit (sky130 libraries count in µm²), so `Chip area` is only comparable within one library. Cross-library comparison is meaningless, which is why this handbook says "five cells" rather than "this circuit has area X".

## Why a synthesized netlist cannot be taped out

A netlist says only who connects to whom. Everything else is missing:

- **No positions**: cells have names, not coordinates. Placement decides where they sit on the die.
- **No clock tree**: `clk` is one ideal net, and the delay to every `dfxtp_1` is assumed to be zero. In a real chip that path is tens of micrometres of metal.
- **Ideal wires**: no resistance, capacitance, crosstalk, or antenna effects. In practice interconnect delay often exceeds gate delay.
- **No DRC or LVS information**: no way to know whether spacing, density, wells, and vias are legal, because there is no geometry yet.
- **Abstract cells**: the library cell's own layout (GDS) has not been placed anywhere.

So synthesis produces the back end's *input*, not a chip. Part III starts at [3.1 Libraries, Standard Cells, and PDKs](../backend/08-libs-pdk.md) and turns this netlist into geometry step by step.

## Two netlist export formats

| Output | Content | Consumed by | Character |
| --- | --- | --- | --- |
| `write_json mapped.json` | JSON | nextpnr, OpenROAD, netlistsvg | Keeps module hierarchy, port directions, parameters, and attributes; machine-friendly |
| `write_blif mapped.blif` | BLIF | ABC, older academic tools, some FPGA flows | Only `.model` / `.inputs` / `.outputs` / `.names` / `.subckt`; a pure Boolean netlist that drops attributes |

The FPGA path uses the former: Yosys writes JSON and nextpnr reads it for placement and routing, as in [4.2 A Full Pass with nextpnr](../fpga/nextpnr/01-nextpnr.md). The ASIC path also uses JSON — OpenROAD's `read_json` takes it directly.

Synthesis rewrote the structure, so we owe a proof that behaviour did not change. Next: [2.4 Formal Verification and LEC](07-formal.md).

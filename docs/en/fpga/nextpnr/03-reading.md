---
title: "nextpnr: reading the output, and the ASIC comparison"
description: "Reading the worst achievable frequency out of nextpnr's critical path report, inspecting placement and congestion in a GUI or as SVG, and comparing the four stages with OpenROAD's ASIC flow."
---

# nextpnr: reading the output, and the ASIC comparison

Once it runs, learn to read: one timing report, one placement image. Then put the same four stages next to an ASIC flow, which is the only way to know which numbers are comparable and which are not.

## Reading the output

### Reading the timing report

Once routing finishes, nextpnr reports the worst achievable frequency per clock domain. The shape of the output is roughly this (numbers are illustrative and change with device, version, and random seed):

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

Read it as two columns: `curr` is the incremental delay of that row, `total` is the accumulated arrival time. `Net` rows are programmable interconnect delay, the `Setup` row is the flip-flop setup time, and the last line converts total delay into a frequency.

- `PASS at 25.00 MHz` in the last line means the `--freq` target was met; `FAIL at ...` means it was not.
- By default a timing failure makes nextpnr exit non-zero without writing a bitstream. Add `--timing-allow-fail` if you want the bitstream first and optimization later.
- For a machine-readable version, pass `--report report.json` (JSON with per-clock $f_{\max}$ and critical paths) and post-process it in a script.

### Looking at the placement

nextpnr can open a GUI (an X server is required; under WSL2 this means WSLg):

```bash
# Re-run with the GUI: inspect cell placement, congestion heat, and the critical path
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --gui

# No window: export SVG instead, handy for documentation or version control
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --placed-svg placed.svg --routed-svg routed.svg
```

`--placed-svg` draws placement only; `--routed-svg` adds the routing. The way to read them: first check whether cells cluster in a few rows (clustering means tightly coupled logic with short wires), then look for dark congestion blocks (dark means that region's interconnect is nearly full, so the router detours or fails outright).

## Against ASIC

The same four stages with two very different resource models — and how that difference decides who fails to converge more often.

### Side by side with OpenROAD

The same four stages, two completely different sets of algorithms and file formats:

| Stage | nextpnr (FPGA) | OpenROAD (the open-source ASIC placer and router) | Constraint language |
| --- | --- | --- | --- |
| Input | Yosys JSON netlist | LEF + Liberty + gate-level Verilog netlist | PCF / LPF / CST versus SDC (Synopsys design constraints, the standard timing constraint format) |
| Placement | Simulated annealing with a timing-driven cost | Analytical global placement plus legalization | — |
| Clock | Dedicated global clock network, assigned by the tool | Explicit clock tree synthesis (CTS) required | — |
| Routing | Graph search over interconnect; wire resources are discrete and fixed | Global routing plus detailed routing | — |
| Output | `.asc` → `.bin` configuration bitstream | DEF + GDSII (layout geometry exchange format) layout | — |

The difference worth remembering is **the clock**: an ASIC clock tree is designed, an FPGA clock network is manufactured in advance. That is why nextpnr has no CTS stage and no `set_clock_uncertainty`.

### Placement and routing: who does which part

The last section compared what the *tools* look like. Zoom into the algorithms and the skeletons almost coincide; only one thing really forks — where the resources come from.

<figure markdown>
  ![The division of labour in place and route: a shared skeleton and two branches](../../assets/figures/fig-pnr-split.svg)
  <figcaption markdown="1">The upper band is the solve skeleton both flows share; below it the two branches split — the left one may only *choose* among resources that already exist, the right one has to *create* the resources as it goes.</figcaption>
</figure>

- The shared skeleton is five things: a netlist hypergraph view (cell / net / pin), a weighted wirelength objective (HPWL or its quadratic relaxation), A\* (A-star, heuristic shortest-path search) routing with history-cost congestion negotiation, a separate legalization stage, and timing-driven weighting of the objective.
- The simplest form of the timing weight is $W(e)=1+\alpha\sum_{p\ni e}c_p^2$, where $c_p$ is the criticality normalized into $[0,1]$ (nextpnr calls it `getCriticalities()`) and $\alpha$ is on the order of 10. Squaring rather than weighting linearly gives near-critical paths overwhelming weight without lifting every path at once.
- The FPGA side is three "no"s: no sizing, no buffer insertion (buffers already in the netlist do not count — the router never creates one), no CTS; even DRC (design rule check) degenerates into a single rule — one wire serves one net.
- That degeneration is also where nextpnr's routing invariants come from: resources are fixed and capacity is 1, so the router must be able to work back from "who took the wire I want" to "who should be ripped up", which is why an arch plugin has to implement calls such as `getConflictingWireWire()`.
- The ASIC side is three "can"s: it can change drive strength, insert buffers, add metal layers, and build the clock tree with CTS on the spot. The feasible region is not given but expanded by the tool — which is also why ASIC iterations are counted in hours to days.

Lay the two side by side and shared versus specific becomes obvious:

| Dimension | Shared (same algorithms) | FPGA only | ASIC only |
| --- | --- | --- | --- |
| Cell view | A hypergraph of cell / net / pin | Cells are device primitives: LUT, FF, BRAM, DSP | Cells are standard cells and macros, hundreds of kinds |
| Placement objective | Weighted wirelength plus timing weight | Assign to a fixed Bel — an assignment problem | Continuous coordinates snapped to row/site, with sizing alongside |
| Legality | A separate legalization stage | `isBelLocationValid()`: discrete, finite, arch-defined | Row alignment, macro spacing, density grids |
| Routing | A\* with history cost and repeated rip-up | Pick a path in a prefabricated wire / pip graph, capacity always 1 | Global plus detailed routing, drawing metal layer by layer, capacity set by track count |
| Clock | Both feed timing analysis | Prefabricated global network, skew fixed by the architecture | Built by CTS, so useful skew is available |
| Physical verification | Both must be manufacturable | Implied by "capacity is 1" | Separate DRC / LVS (layout versus schematic) engines |
| Iteration cost | — | Minutes, so you re-run freely | Hours to days, so trial and error costs money |

!!! note "Reference project: RustEDA's RustROAD walks through all three ASIC “can”s"
    The physical-implementation module of [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) is a pure-Rust open-source ASIC back end, which maps neatly onto the right-hand column above: macro placement uses deterministic simulated annealing with the cost $C=\mathrm{HPWL}+w_1\cdot\mathrm{halo}+w_2\cdot\mathrm{overlap}$ (halo: the minimum clearance reserved around a macro so neighbours do not crowd it) — the same family as nextpnr's placers; global placement switches to ePlace, writing "even density" as an electrostatic field $\min_q W(q)+\lambda\int(\rho-\rho_{\text{target}})^2$ and then legalizing into rows and sites; CTS inserts a clock buffer tree; resize and STA (static timing analysis) form a violation-driven loop that upsizes, inserts buffers and edits fanout each round, legalizing locally in microseconds and handing over to routing only once DRVs (design rule violations) are clear; routing violations are ripped up and rerouted, with a separate antenna loop that inserts diodes or switches layers whenever $AR=A_{\text{metal}}/A_{\text{gate}}\le CAR$ is exceeded.
    What deserves attention is the exit condition of every one of those loops — all of them exit on "cleared", not on "ran N rounds". That is the mirror image of `--timing-allow-fail` in “Reading the timing report”: an FPGA may hand you a bitstream with failing timing, while an ASIC loop refuses to move on until DRVs are clean. Its documentation also states the boundary honestly: full-chip detailed routing is not yet signoff-certified, and the current strategy is "sign off inside each block, assemble at the top with abstracts" — so when we say the tool expands the feasible region, we should say how far.

So nextpnr's `bindBel` / `bindWire` / `bindPip` have something in common: each occupies a resource that **already exists**. An ASIC tool has no matching "occupy" action, only "create" — **an FPGA picks a route through a maze that was built for it, while an ASIC lays the maze down as it routes.**

## Next

The last page goes back to the device itself: resources, clock resources and MMCMs — [4.2.4 Resources and clocks](04-clocks.md).

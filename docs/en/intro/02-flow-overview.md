---
title: 1.2 The Whole Flow at a Glance
description: The seven stages, their input and output files, the three real re-work loops, and how to read convergence numbers such as WNS, TNS, and DRC counts.
---

# The Whole Flow at a Glance

The previous section split EDA into three layers; this one opens up the middle layer. From one line of RTL to a GDSII file a design passes seven stages, and each stage eats one file and spits out another. When you finish, you should be able to name the input and output of any step, know which report catches it when it stalls, and understand why the arrows in a flow diagram point backwards.

## One main line: seven stages, simulation listed separately

The main line of digital IC design is fixed; only the tools change. The table follows the file naming used by OpenROAD-flow-scripts, and flows elsewhere look much the same:

| Stage | Input | Output files | Typical open-source tools | What failure looks like |
|---|---|---|---|---|
| 1. Design entry (RTL) | Spec, human intent | `and_or.v` | Editor + Verilator lint (static checks on code shape, no simulation) | Non-synthesizable constructs; the synthesizer errors out |
| 2. Simulation and verification | RTL + testbench (the software shell that drives clock and stimulus and checks the outputs) | Waveforms `.vcd`, logs | Icarus Verilog, Verilator, GTKWave | Wrong function; you can see it, but the flow cannot continue |
| 3. Logic synthesis | RTL + `.sdc` (Synopsys design constraints, the timing constraint file) + `.lib` | `1_synth.v`, `.json` | Yosys | Area over budget, or estimated timing already failing |
| 4. Floorplan and power | Netlist + `.lef` + area target | `2_floorplan.def` | OpenROAD | Utilization too high, macros (pre-built fixed-size blocks such as SRAMs and analog IP) do not fit, PDN insufficient |
| 5. Placement | `2_floorplan.def` | `3_place.def` | OpenROAD | Local density blow-ups, congestion, timing degrading |
| 6. Clock tree synthesis (CTS: distributing the clock to every flip-flop with balanced arrival times) and STA (static timing analysis: computing path delays instead of simulating) | `3_place.def` | `4_cts.def`, timing reports | OpenROAD (TritonCTS), OpenSTA | Setup / hold violations, skew (the spread in clock arrival time across flip-flops) that will not come down |
| 7. Routing | `4_cts.def` | `5_route.def` | OpenROAD (FastRoute / TritonRouter) | DRC violations, antenna violations, crosstalk |
| 8. Signoff | `5_route.def` + `.spef` | `6_final.gds`, signoff reports | OpenSTA, KLayout, Magic + Netgen | DRC / LVS fail; the chip is scrap |

!!! note "Why eight rows when the heading says seven stages"
    The main line is seven stages (RTL, synthesis, floorplan and power, placement, CTS and STA, routing, signoff). Simulation is listed as row 2 on its own because it is the one station that both produces independent artifacts and can be skipped entirely (at the price of debugging on silicon). The full-flow figure below is counted the same way: seven stage boxes, plus a simulation box and GDSII as the endpoint. The "seven-step flow" you hear in a project and this eight-row table are the same thing.

## FPGA: same front end, different back end

Replace everything after row 3 and you get the FPGA (field-programmable gate array, a chip whose logic and interconnect are set by loading configuration data) flow. After synthesis the design is no longer mapped to standard cells but to lookup tables (LUTs — small memories that implement any function of a few inputs) and flip-flops, routing happens on interconnect resources predefined by the vendor, and the final artifact is a bitstream (the configuration data that defines FPGA interconnect and logic) rather than a layout:

<figure markdown>
  ![The FPGA flow](../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">The top half (RTL and synthesis) is identical to ASIC; the fork is at technology mapping — one branch into a standard-cell library, the other into LUT4 + FF + BRAM + DSP.</figcaption>
</figure>

Three sentences cover the difference:

1. **The back end targets something else.** ASIC (application-specific integrated circuit) turns a netlist into geometry (rectangles, layers, vias); FPGA turns a netlist into configuration bits.
2. **Signoff means something else.** ASIC has DRC / LVS / RCX answering "can this be manufactured"; FPGA has none of that, but it must check resource usage and routability.
3. **The cost of a change differs.** An ASIC change means new masks; an FPGA change means reloading a bitstream. That is why prototyping always starts on an FPGA.

## Files are contracts

Every stage's output is the next stage's input, so **the format is the interface**. Understanding that is worth more than memorizing tool names: tools are replaceable, byte streams are not. Three groups of formats cover the whole path:

<figure markdown>
  ![Design data formats](../assets/figures/fig-formats.svg)
  <figcaption markdown="1">The left group is design data (RTL, constraints, netlist), the middle is libraries and PDK, the right is physical and parasitic; synthesis and place-and-route read the left and middle groups together.</figcaption>
</figure>

- **Design data**: `.v` / `.sv` are human-written, `.sdc` / `.xdc` are constraints, `.v` / `.blif` / `.json` are netlists — the same `.v` extension means different things at the two ends, RTL at the front and gates at the back.
- **Libraries**: `.lib` (Liberty) supplies timing and power models, `.lef` (library exchange format) supplies cell footprints and pin locations. Synthesis needs only the first; place and route need both.
- **Physical**: `.def` (design exchange format) is the on-disk layout database used during place and route, `.spef` (standard parasitic exchange format) holds extracted parasitic RC, and `.gds` is the final geometry.

!!! warning "The most common beginner mistake: mismatched file versions"
    Pair version A of a synthesized netlist with version B of the constraints and the tool will usually not complain — it will hand you a timing report that looks fine and is wrong. Whenever the netlist changes, confirm the constraints and libraries changed with it. That is the first thing to check when a number looks off.

## Why the flow is a loop, not a line

A straight line only exists in the ideal case. In a real project every step can send the result back, and the three red dashed edges in the figure are the three most common returns:

<figure markdown>
  ![The ASIC flow with its three re-work loops](../assets/figures/fig-flow-asic.svg)
  <figcaption markdown="1">The spine is a left-to-right row of boxes (nine of them, simulation counted separately); the three red dashed edges are re-work loops — ①② drawn below, ③ above, numbered to match the table.</figcaption>
</figure>

- Follow where each dashed edge leaves and lands to see which stage learned something new.

| Re-work loop | Trigger | Usual fix |
|---|---|---|
| ① Synthesis ↔ placement | WNS collapses after placement; synthesis was too optimistic about wirelength | Go back to synthesis: tighten constraints, change strategy, resize cells, sometimes restructure RTL |
| ② Routing ↔ placement | The router cannot finish; congestion or a pile of DRC violations | Go back to placement: lower utilization, add halos (minimum keep-out around a macro so wires cannot crowd it) around macros, move pins and macros |
| ③ Signoff ↔ placement (including CTS) | Timing degrades once real RC is extracted; signoff is more pessimistic than the router's estimate | Redo CTS or placement, or revisit the constraints themselves |

All three share one cause: **information only becomes accurate late**. Synthesis does not know real wirelength, placement does not know the real routing topology, routing does not know real parasitics. So the flow is not "converging on the truth step by step" but "replacing a cheap estimate with a more expensive, more accurate model" — and every replacement can force a redo.

## Convergence: four numbers decide when you are done

A flow does not "finish", it *converges*. Only a few numbers matter, and their definitions matter more than their values (actual values change with the library, tool version, and design):

| Metric | Definition | What it tells you |
|---|---|---|
| WNS (worst negative slack) | The smallest (most negative) slack over all paths | How far the worst path misses |
| TNS (total negative slack) | Sum of slack over all violating paths | How many paths are failing, and how badly |
| DRC violation count | Number of geometries breaking design rules | Whether it can be manufactured |
| Area / utilization | Total cell area ÷ core area | Whether there is room left for buffers and wires |

The WNS/TNS relationship is worth remembering separately: WNS names the single worst path, TNS tells you how many paths are dragging.

$$
\text{WNS} = \min_{p \in P} \text{slack}(p),
\qquad
\text{TNS} = \sum_{p \in P,\; \text{slack}(p) < 0} \text{slack}(p)
$$

So the repair order is usually: bring WNS back near zero first (the worst path sets your frequency), then look at how much TNS remains (yield and robustness), and finally check whether DRC and utilization still have headroom.

## One command for the whole flow

In an open-source flow these stages are wrapped in a Makefile, and a single `make` walks them in order, leaving a file behind at each stop:

```bash
# Run from the root of the OpenROAD-flow-scripts repository
make DESIGN_CONFIG=./designs/sky130hd/gcd/config.mk
# The flow advances stage by stage and writes into results/:
#   1_synth.v → 2_floorplan.def → 3_place.def → 4_cts.def → 5_route.def → 6_final.gds
# reports/ gets timing and area reports per stage, logs/ gets full tool logs

make help
# Lists every available target (per-stage targets, clean, reports, ...);
# the exact parameters for your checkout are whatever help and the README say
```

Do not stare at the screen the first time. Let it finish, then read `logs/` in directory order — that is the vertical spine of the flow diagram made real. Part IV splits the same command into individual invocations and shows where each parameter comes from.

The whole thing runs in one go because OpenROAD puts these stages in a single process: each stage is a separate tool instance (`rsz`, `dpl`, `cts`, `grt`, `drt`, `rcx`, `ppl`, `mpl`, `pdn`), and they all share one `dbDatabase` object.

<figure markdown>
  ![OpenROAD: all tools, one process, one database](../assets/figures/flow/openroad-01-single-db.webp)
  <figcaption markdown="1">The tools are not separate processes; they are components sharing one OpenDB instance under the `OpenRoad` object.</figcaption>
</figure>

- Upstream tools only write OpenDB and downstream tools only read it; tools never talk to each other. The `.def` files `make` leaves in `results/` are for external tools and archiving, not the only channel between stages.
- `dbDatabase` is the one shared object; each tool class has exactly one instance and keeps its state inside it, with no global statics.
- There are only four kinds of external input: LEF/DEF, Liberty, SDC, and Verilog. Tcl and Python drive the database through SWIG (a tool that wraps C++ interfaces so scripting languages can call them).
- OpenDB stores objects in paged tables of 128 entries; a handle is a 32-bit `dbId` (7 bits of page number, 25 bits of index within the page) that survives a save and reload.

## Three reading paths

This handbook is organized along the main line, but you do not have to read it in order:

| Your goal | Suggested path | Safe to skip |
|---|---|---|
| Understand the concepts, no hands-on | [1.1](01-what-is-eda.md) → 1.2 → 1.3 → the concept manual | Every command and lab |
| Actually run the flow once | 1.2 → the two labs in Part V → then re-read Parts II and III | Algorithm details |
| You have an FPGA board on the desk | 1.1 → 1.2 (the FPGA subsection only) → Part IV | All of physical design |

## Next

Every step in the flow needs a tool, and those tools have long been dominated by three vendors. [1.3 Tools and the open-source ecosystem](03-ecosystem.md) gives a task-to-tool table and draws the line where the open-source column is genuinely sufficient today and where it still falls short.

---
title: Clock Trees and Timing Analysis
description: Latency and skew once the clock becomes real wires, what CTS optimises, and how arrival, required, and slack decide whether setup and hold both pass across corners.
---

# Clock Trees and Timing Analysis

The clock is the one signal on a chip that must reach almost everywhere at almost the same moment. Right after synthesis the tool pretends it does: zero delay, zero skew. On silicon the clock is metal and buffers too, so it acquires both delay and delay difference.

This section first covers what clock tree synthesis (CTS) drives down, then uses the same numbers to explain what static timing analysis (STA) computes.

## From ideal clock to real clock

After placement, `clk` is still only a logical connection between the port and each flip-flop's `CK` pin. CTS turns it into an actual tree:

<figure markdown>
  ![A clock tree](../assets/figures/fig-clock-tree.svg)
  <figcaption>The root is the clock port, three levels of buffers fan out, and the leaves are the flip-flop CK pins. Keep the two definitions apart: skew is the difference between leaf arrivals, latency (insertion delay) is the absolute root-to-leaf delay.</figcaption>
</figure>

$$\mathrm{skew}=\max_{i}\,t_{\text{leaf},i}-\min_{i}\,t_{\text{leaf},i},\qquad
\mathrm{latency}=\overline{t_{\text{leaf}}}-t_{\text{root}}$$

- **Latency (insertion delay)**: the absolute time from port to leaf. It does not affect whether two flip-flops agree with each other, but it does affect timing at the chip boundary.
- **Skew**: the difference between leaf arrivals. It feeds straight into setup and hold — an early clock edge eats into the data path's budget.

Before CTS, STA uses an ideal clock; afterwards, a propagated clock, where the tool accumulates delay along the real tree. This mode switch is one of the most overlooked moments in the back end: many "timing got worse after CTS" reports are just the model moving from fiction to fact.

## What CTS optimises

CTS is a constrained optimisation: push skew inside its target (usually far below 5% of the clock period) while keeping latency controlled and power and area from blowing up. Five levers:

1. **Balanced tree structure**: an H-tree or balanced buffer tree so that every leaf sees a similar depth and wire length, hence a similar delay;
2. **Buffer sizing**: strong buffers at high-fanout branches, weak ones near leaves, to limit overshoot and power;
3. **NDR (non-default rule)**: wider wires and double spacing on the clock, cutting resistance and crosstalk at the cost of routing resources;
4. **Clock gating checks**: gating cells must sit at the right point in the tree without adding skew;
5. **Leaf load balancing**: split nodes that drive too much, so no single branch is dragged down.

| Metric | Meaning | Typical target |
| --- | --- | --- |
| skew | max leaf arrival minus min | far below the period, often 3%–5% |
| insertion delay | average root-to-leaf delay | small, and similar across branches |
| transition | clock rise/fall time | within the library max_transition |
| clock buffer count | buffers inserted in the tree | bounded by area and power budget |
| clock power | dynamic power of the clock network | often 20%–40% of chip dynamic power |

The clock network toggles more than anything else on the chip, so its share of power is naturally high. CTS is never a single-objective "drive skew to zero" problem.

## STA: the circuit as a directed graph

The model is beautifully simple: every cell and every wire segment is a directed edge carrying a delay; walking a path from its start and summing gives the arrival time. Each endpoint also has a latest allowed time (required), and the difference is slack.

<figure markdown>
  ![One timing path](../assets/figures/fig-sta-path.svg)
  <figcaption>The launch clock pushes data out of FF1, through combinational logic, to be captured by FF2 at the next edge. Four delays matter: Tclk2q, Tlogic, the clock arrival difference Tskew, and FF2's setup requirement.</figcaption>
</figure>

$$\mathrm{slack}=\mathrm{required}-\mathrm{arrival},\qquad
\mathrm{required}=T_{\text{period}}+T_{\text{skew}}-T_{\text{setup}}$$

Negative slack is a violation. The path with the smallest slack is the critical path, and every optimiser watches it. `report_checks` prints exactly this triple — arrival, required, slack — plus the incremental delay of each stage.

## Setup and hold: two opposite deadlines

Setup and hold are two requirements the same flip-flop places on data, in opposite directions:

<figure markdown>
  ![Setup and hold windows](../assets/figures/fig-setup-hold.svg)
  <figcaption>The shaded band is the window in which data must stay stable: Tsetup before the active edge, Thold after it. Data landing inside the window is a violation; the red notes at the bottom distinguish "arrived too late" from "changed too fast".</figcaption>
</figure>

- **Setup**: data must be stable Tsetup before the clock edge. A violation means the data came too late — the path is too long or the period too short.
- **Hold**: data must stay stable Thold after the edge. A violation means the data changed too fast — the path is too short, and this has nothing to do with the period.

Their corner dependence is exactly opposite, which is the fundamental reason STA runs multiple corners:

| Check | Worst corner | Why |
| --- | --- | --- |
| setup | slow `ss` (low voltage, high temp) | cells and wires slow down, arrival grows, required does not |
| hold | fast `ff` (high voltage, low temp) | the data path speeds up and races past the edge |

!!! warning "You cannot fix hold by slowing the clock"
    A setup violation can be fixed by lowering frequency (longer period, larger required). Hold's required contains no period term, so lowering frequency does nothing — you must add delay to short paths or adjust the tree. That is why "fix setup first, then look at hold" is the wrong order; many flows make hold clean first.

## OCV, CPPR, and AOCV/POCV

On real silicon, identical cells are not identical: some are fast, some slow. This is on-chip variation (OCV), and tools model it by multiplying the delay along the worst path by a derate factor (1.05, say) to keep margin.

That is pessimistic twice over: if the launch and capture clocks share a segment of the tree, that segment cannot simultaneously be slowest and fastest. CPPR (common path pessimism removal) credits the difference back:

$$\text{credit}=(\text{late}-\text{early})\big|_{\text{common path}}$$

AOCV and POCV are finer models: AOCV scales the derate with path depth and physical distance, while POCV treats delay as a random variable and sums statistically (mean plus variance). Different names, same purpose — be less conservative. Excess conservatism makes designs chase violations that do not exist.

## DRV: check these three first

A design rule violation (DRV) is not a functional error, but it breaks the assumptions of the timing model:

| DRV | Meaning | Typical cause |
| --- | --- | --- |
| max_transition | edges may not be too slow | weak driver, excessive fanout |
| max_capacitance | total load on one output is capped | too many inputs on one net |
| max_fanout | instances driven by one output is capped | reset/enable signals spread too wide |

DRVs usually show up inside timing reports (`-fields` prints slew and cap), and `report_check_types -violators` lists every limit exceeded at once. Fixing DRVs often fixes timing for free: insert buffers, split loads, upsize drivers — the same three moves improve edges and delay together.

## Reading reports in OpenSTA / OpenROAD

```tcl
# Load two corners; setup needs ss, hold needs ff, and one alone cannot decide anything
read_liberty $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__ff_n40C_1v95.lib

# Read the netlist and link it; failure here usually means a missing library cell
read_verilog netlist/and_or.v
link_design and_or

# Read constraints: period, I/O delays, exceptions all live here
read_sdc constraints/and_or.sdc

# Report worst setup and hold paths with slew/cap/input pins, three digits
report_checks -path_delay min_max -fields {slew cap input_pins} -digits 3

# Summaries: total negative slack and worst negative slack; both zero means clean
report_tns
report_wns

# List only the limit violations (transition/cap/fanout); no output means no DRVs
report_check_types -violators
```

Our example has five cells and one flip-flop, so the path count is tiny and `report_checks` fits on one screen. On a real design it prints only the worst few paths; use `-group_count` or report group by group.

!!! tip "Confirm the clock mode first"
    When the numbers do not add up, first check whether the clock is ideal or propagated and whether the period is really the one in the SDC. With the wrong clock mode, every slack downstream is untrustworthy.

## Ways to repair a violation

| Move | Effect | Cost |
| --- | --- | --- |
| Lower the frequency | larger required, removes setup violations outright | lost performance, a requirements change |
| Add pipelining | cuts a long combinational path in two | extra registers and cycles |
| Resize / swap to LVT cells | shorter delay, sharper edges | more area and leakage |
| Insert buffers | breaks long wires, strengthens drive | area and power, possibly new skew |
| Shorten physical distance | place related cells closer | limited by the floorplan |
| Reduce fanout | split a high-fanout net | more instances |

Repairing a violation is always a trade between performance, area, and power. Nothing is free.

## Next

Once timing converges, positions, the clock tree, and buffers are fixed, and all that remains is drawing these connections as metal. This is also the step that can overturn earlier conclusions: parasitics introduced by routing change every slack, see [3.4 Routing](11-routing.md).

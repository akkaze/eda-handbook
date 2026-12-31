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
  <figcaption markdown="1">The root is the clock port, three levels of buffers fan out, and the leaves are the flip-flop CK pins. Keep the two definitions apart: skew is the difference between leaf arrivals, latency (insertion delay) is the absolute root-to-leaf delay.</figcaption>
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
  <figcaption markdown="1">The launch clock pushes data out of FF1, through combinational logic, to be captured by FF2 at the next edge. Four delays matter: Tclk2q, Tlogic, the clock arrival difference Tskew, and FF2's setup requirement.</figcaption>
</figure>

$$\mathrm{slack}=\mathrm{required}-\mathrm{arrival},\qquad
\mathrm{required}=T_{\text{period}}+T_{\text{skew}}-T_{\text{setup}}$$

Negative slack is a violation. The path with the smallest slack is the critical path, and every optimiser watches it. `report_checks` prints exactly this triple — arrival, required, slack — plus the incremental delay of each stage.

The clock modes and the two directions, in one picture:

<figure markdown>
  ![The two clock modes, and the arrival / required directions](../assets/figures/fig-sta-directions.svg)
  <figcaption markdown="1">Top: ideal versus propagated clock mode. Bottom: arrival forward, required backward. The strip at the bottom: slack is always their difference.</figcaption>
</figure>

- **Ideal (default)**: used before placement and routing, the clock network delay is discarded and skew is recorded as 0 — good for budgeting only;
- **Propagated**: used after placement and routing, the real delay from the clock source to the launch and capture flip-flop pins is accumulated, so $\text{clock skew}=t_{\text{capture}}-t_{\text{launch}}$ turns from an assumption into a measured quantity;
- **arrival (forward)**: each stage looks up its intrinsic delay from the previous stage's transition, giving the cascade "transition → delay → new transition" that accumulates to the capture end;
- **required (backward)**: starting at an output port or data pin, subtract stage by stage under the setup or hold constraint, all the way back to the same launch clock edge;
- **slack**: $\text{slack}=\text{required}-\text{arrival}$, both recorded relative to the launch clock edge.

<figure markdown>
  ![The four steps of static timing analysis](../assets/figures/sta/sta-01-four-steps.webp)
  <figcaption markdown="1">STA runs no simulation: it reads the gate-level netlist, the timing library and the SDC, walks every path in the timing graph, and checks setup and hold one by one.</figcaption>
</figure>

- Input and modelling: the netlist gives connectivity, the `.lib` gives each arc its delay, the SDC gives clocks and input/output delays.
- Timing graph and paths: vertices are pins and edges are arcs, grouped by start point (input port or flip-flop) and end point, taking both the slowest and the fastest case.
- Setup and hold: $T_{\text{setup}}$ wants data stable before the edge, $T_{\text{hold}}$ wants it stable after; a negative slack is a violation.
- Report and converge: fix the worst path, re-run, until every slack is positive — it answers whether timing closes, not whether the logic is right.

## Setup and hold: two opposite deadlines

Setup and hold are two requirements the same flip-flop places on data, in opposite directions:

<figure markdown>
  ![Setup and hold windows](../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">The shaded band is the window in which data must stay stable: Tsetup before the active edge, Thold after it. Data landing inside the window is a violation; the red notes at the bottom distinguish "arrived too late" from "changed too fast".</figcaption>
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

The derivation, the CRPR credit formula, and where each generation applies are in [3.7 OCV: on-chip variation](18-ocv.md).

<figure markdown>
  ![Timing signoff: positive slack in every corner](../assets/figures/sta/sta-04-corner-pairs.webp)
  <figcaption markdown="1">Timing signoff reads the worst combination across all corners, never the typical case.</figcaption>
</figure>

- Setup fears slow (slow process, low voltage, hot), hold fears fast (fast process, high voltage, cold), and both must hold on the same parasitics.
- Negative slack is a violation, in ns or ps; $\text{setup slack}=(T+t_{\text{capture}}-t_{\text{launch}})-t_{\text{data}}-t_{\text{setup}}$.
- Three things easy to miss: OCV/AOCV/POCV modelling, the CPPR credit, and CRPR with SI crosstalk.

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

## Buffers: drive strength and fixing violations

The "insert buffers" row in that table is the one that comes up most often, yet what it changes is not how long the path is but how much capacitance the driver sees and how steep the edge becomes.

<figure markdown>
  ![Drive strength: making the edge steeper](../assets/figures/clock/clock-fix-01-drive-strength.webp)
  <figcaption markdown="1">With the load capacitance fixed, a larger drive current charges and discharges faster: a weak driver shows a long transition time $t_r$, a strong driver a short one. The lower half uses three inverter stages to show progressive scaling — small front stage, large back stage, output current growing stage by stage, which steepens the edge and pulls down both the input transition time and the delay of the next stage.</figcaption>
</figure>

<figure markdown>
  ![What buffers can and cannot fix](../assets/figures/clock/clock-fix-02-what-buffers-fix.webp)
  <figcaption markdown="1">The left column is the four things a buffer does fix: excessive fanout (the driver now feeds one input), an isolated load, a long wire with too slow an edge (progressive scaling steepens it), and excessive clock skew (a symmetric network brings branch arrivals together). The right column is what it cannot fix: too many levels of logic, asynchronous clock crossings, hold violations (the data moves too fast, which needs added delay, not added drive), and the area and power budget — every buffer costs both.</figcaption>
</figure>

The judgement line at the bottom is worth remembering: first decide whether the violation comes from load and skew, or from logic structure and clock domains. Buffers help with the former; only restructuring helps with the latter.

## Clock gating: the saving and its price

The clock is the most frequently switching network on the chip, and we said earlier it often accounts for 20%–40% of dynamic power. Gating turns that switching off on demand: an enable signal decides whether the clock reaches the downstream registers at all.

<figure markdown>
  ![How clock gating works](../assets/figures/clock/clock-gating-01-principle.webp)
  <figcaption markdown="1">On the left, an ungated flip-flop: the clock keeps switching even when the data does not change. On the right, an AND gate controlled by EN sits in the clock path; while EN is low the clock stalls and the flip-flop stops switching. The bottom line states the essence — an enable signal controls whether the clock is delivered downstream, and the gated-off branch stops producing dynamic switching power.</figcaption>
</figure>

<figure markdown>
  ![Where the saving comes from](../assets/figures/clock/clock-gating-02-power.webp)
  <figcaption markdown="1">In $P=\alpha C V^2 f$ the term $\alpha$ is the switching activity: ungated, the clock tree and the flip-flop clock pins switch every cycle, so $\alpha\approx 1$; gated off, the disabled branch goes to $\alpha\to 0$. The three bands below scope the effect — the clock tree network and the flip-flop clock pins can be eliminated directly, while the data path is unaffected; the last line stresses that the saving follows the capacitance of the gated-off part and the fraction of time it is off, not the number of gating cells.</figcaption>
</figure>

<figure markdown>
  ![The timing impact of gating](../assets/figures/clock/clock-gating-03-timing-impact.webp)
  <figcaption markdown="1">The gating cell is itself a delay source on the clock path: gating adds $t_{\text{gote}}$, but the branches now diverge from one common gating point, so skew actually shrinks. The table splits the effects: setup keeps its margin, hold must be re-checked, and skew goes down.</figcaption>
</figure>

!!! warning "The timing risk of the enable signal"
    A gating cell wires EN straight into the clock path, so an EN that changes near an active clock edge can chop the output into a half pulse and the downstream flip-flops capture a clock that is too narrow. That is why an integrated clock gating cell (ICG) latches EN while the clock is low: the enable must meet setup and hold like any data signal, and CTS still has to place the gating cell at the right point of the tree without adding skew.

## The clock tree: buffers, fanout, and skew

What CTS really does is build a tree out of buffers, so start by looking at the buffer itself.

<figure markdown>
  ![A buffer: a circuit that amplifies drive](../assets/figures/clock/clock-tree-01-buffer-basics.webp)
  <figcaption markdown="1">A buffer is "one input, several in-phase outputs": the output keeps the input's phase while the drive current is amplified. Top right compares driving one load with driving four — the larger the fanout, the more drive strength is needed. The middle shows hierarchical buffer insertion splitting a high-fanout net into stages of growing drive, and the bottom timeline compares a short and a long branch, whose arrival difference is skew.</figcaption>
</figure>

<figure markdown>
  ![Multi-level branching: from one long chain to a tree](../assets/figures/clock/clock-tree-02-fanout-tree.webp)
  <figcaption markdown="1">A long chain asked to drive many loads is rewritten as a layered tree: the root buffer drives only a few buffers in the next layer, each of which drives a further layer, so the load is divided stage by stage and every stage keeps a steep edge. That is where the name "clock tree" comes from — not one wire, but a tree.</figcaption>
</figure>

<figure markdown>
  ![Skew: making all flip-flops see the clock at nearly the same time](../assets/figures/clock/clock-tree-03-skew.webp)
  <figcaption markdown="1">Before insertion, each branch runs on its own fabric wire, path lengths differ, and arrival times scatter; after a BUFG is inserted the branches start from one buffer with symmetric paths and arrivals close up. The timeline in the middle puts the two cases side by side, the formula is $\text{skew}=t_{\text{capture}}-t_{\text{launch}}$, and the footnote notes that the smaller the skew, the more of the timing budget can be left for data.</figcaption>
</figure>

<figure markdown>
  ![Clock skew in STA: propagated mode](../assets/figures/clock/clock-tree-04-propagated-skew.webp)
  <figcaption markdown="1">After CTS, STA must switch to propagated mode; the table below compares it with ideal mode.

  - The clock edge is no longer assumed ideal but traced from the clock source through real buffers and wire delay to each flip-flop's clock pin, so $\text{skew}=t_{\text{clk,capture}}-t_{\text{clk,launch}}$ comes from actual arrival times.
  - The comparison table below lists the difference between ideal and propagated modes — the first assumes the clock arrives instantly and counts only logic delay, the second folds the clock network's own delay into setup and hold.
  </figcaption>
</figure>

## Slack: margin, two checks, and the top frequency

<figure markdown>
  ![The definition of slack](../assets/figures/sta/slack-01-definition.webp)
  <figcaption markdown="1">Slack is written as the difference between two times: when the data actually arrives (arrival) and when it is required to arrive (required). The card breaks each side into its components, and the $\text{slack}=\text{required}-\text{arrival}$ at the bottom is the starting point for everything else — positive means margin, negative means violation.</figcaption>
</figure>

<figure markdown>
  ![Two checks, two slacks](../assets/figures/sta/slack-02-setup-hold.webp)
  <figcaption markdown="1">The setup and hold checks, each with its own formula pointing the other way.

  - Setup uses the slowest path: $\text{slack}_{\text{setup}}=\text{required}_{\text{setup}}-\text{arrival}_{\max}$, negative meaning the data cannot settle before the capture edge.
  - Hold uses the fastest path: $\text{slack}_{\text{hold}}=\text{arrival}_{\min}-\text{required}_{\text{hold}}$, negative meaning the new value comes too early while the old one is not yet held.
  - The two formulas point in opposite directions, which is why a timing model must supply both max_delay and min_delay.
  </figcaption>
</figure>

<figure markdown>
  ![What the sign of slack means](../assets/figures/sta/slack-03-positive-negative.webp)
  <figcaption markdown="1">The same slack number reads differently depending on sign and size: a large positive value is comfortable margin, a value close to zero means the path is already at the limit, and a negative value is a violation that the reporting tool will list first. Before deciding to fix anything, decide which band it falls in.</figcaption>
</figure>

<figure markdown>
  ![From slack to the top frequency](../assets/figures/sta/slack-04-fmax.webp)
  <figcaption markdown="1">Four paths compared by slack, with the worst one settling the design's fmax.

  - The most negative of the four paths laid out by slack is the critical path (path C here).
  - Substituting it into $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ gives $T_{\min}=T_{\text{clk}}+0.3\ \text{ns}$, and $f_{\max}=1/T_{\min}$ then gives the frequency of the whole design.
  - A design's fmax is decided by its single worst path.
  </figcaption>
</figure>

## Next

Once timing converges, positions, the clock tree, and buffers are fixed, and all that remains is drawing these connections as metal. This is also the step that can overturn earlier conclusions: parasitics introduced by routing change every slack, see [3.4 Routing](routing/01-problem.md).

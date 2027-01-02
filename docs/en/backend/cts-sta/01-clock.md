---
title: "Clock trees: from an ideal clock to STA"
description: "Why the real clock has latency and skew, what CTS actually pushes down, and how STA reads the circuit as a directed graph — plus setup and hold, OCV and CPPR."
---

# Clock trees: from an ideal clock to STA

The clock is the one signal on a chip that must reach almost everywhere at almost the same moment. Right after synthesis the tool pretends it does: zero delay, zero skew. On silicon the clock is metal and buffers too, so it acquires both delay and delay difference.

This section first covers what clock tree synthesis (CTS — fanning one clock out into a tree that reaches every flip-flop while balancing the arrivals at its leaves) drives down, then uses the same numbers to explain what static timing analysis (STA — no simulation, just delays summed along each path) computes.

## From ideal clock to real clock

After placement, `clk` is still only a logical connection between the port and each flip-flop's `CK` pin. CTS turns it into an actual tree:

<figure markdown>
  ![A clock tree](../../assets/figures/fig-clock-tree.svg)
  <figcaption markdown="1">The root is the clock port, three levels of buffers fan out, and the leaves are the flip-flop CK pins.</figcaption>
</figure>

- Keep the two definitions apart: skew is the difference between leaf arrivals, latency (insertion delay) is the absolute root-to-leaf delay.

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

A real tool (TritonCTS) splits the job into five steps: build the table, cluster sinks, build the tree, materialize, and clean up.

<figure markdown>
  ![The five steps of TritonCTS](../../assets/figures/clock/clock-tree-05-tritoncts-steps.webp)
  <figcaption markdown="1">From sink clustering to a recursive generalized H-tree, with a lookup table replacing exact STA inside the recursion.</figcaption>
</figure>

- **① Characterization**: sweep (slew, load) pairs — slew being the transition time an edge needs to swing from low to high or back — and call OpenSTA to measure each segment, writing a table keyed by `(length, load, slew)`
- `CtsOptions` controls `sink_clustering_size`, `max_diameter`, `slew_steps`, and `cap_steps`.
- **② Sink clustering**: greedily match nearby sinks, insert a leaf buffer at the cluster center, and connect them with `ClockSubNet`.
- **③ Recursive generalized H-tree**: bisect regions recursively, looking up `TechChar` for each segment's delay / slew instead of running exact STA, then `legalizeOneBuffer()` makes the coordinates legal (snapped to the nearest legal row and site).
- **④ Materialize**: `writeDataToDb()` writes to the database in one go — `ClockInst → dbInst`, `ClockSubNet → dbNet`, then connect `dbITerm`.
- **⑤ Balance and repair**: `LatencyBalancer` inserts delay buffers from measured STA arrivals, and `repairClockNets` fixes slew / cap violations.

So construction only writes logical coordinates, materialization is a one-way transaction, and balancing compensates the table estimate with measured values. The two-world comparison makes it clearer:

<figure markdown>
  ![How the logical clock tree lands in OpenDB](../../assets/figures/clock/clock-tree-06-tritoncts-db.webp)
  <figcaption markdown="1">The logical world only knows `ClockInst` / `ClockSubNet`; `writeDataToDb` turns them into `dbInst` / `dbNet` / `dbITerm` / `dbWire`.</figcaption>
</figure>

- **The logical world (construction)**: `Clock` is the top container, `ClockInst` carries `isClockBuffer()` / `getOutputCap()` and ideal coordinates `x, y`, and `ClockSubNet` records `driver → sinks` — all transient.
- **`TechChar`, the electrical table**: `key = (length, load, slew)`, `value = WireSegment(delay, slew, power)`, generated by on-the-fly sweeps so H-tree construction gets constant-time lookups.
- **The physical world (OpenDB)**: `dbInst` is the buffer instance (`getMaster()` / `getLocation()` / `getOrient()`), `dbNet` the clock net, `dbITerm` the pin connection (`getMTerm()` / `connect`), and `dbWire` the encoded routing geometry (read through a `Decoder`).
- `getInstObj()` only points back at `dbInst` after materialization — before that there is no physical object to return.

## STA: the circuit as a directed graph

The model is beautifully simple: every cell and every wire segment is a directed edge carrying a delay; walking a path from its start and summing gives the arrival time. Each endpoint also has a latest allowed time (required), and the difference is slack.

<figure markdown>
  ![One timing path](../../assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">The launch clock pushes data out of FF1, through combinational logic, to be captured by FF2 at the next edge. Four delays matter: Tclk2q, Tlogic, the clock arrival difference Tskew, and FF2's setup requirement.</figcaption>
</figure>

$$\mathrm{slack}=\mathrm{required}-\mathrm{arrival},\qquad
\mathrm{required}=T_{\text{period}}+T_{\text{skew}}-T_{\text{setup}}$$

Negative slack is a violation. The path with the smallest slack is the critical path, and every optimiser watches it. `report_checks` prints exactly this triple — arrival, required, slack — plus the incremental delay of each stage.

Inside the tool that graph is stored as a vertex table, an edge table, and a list of path tags per vertex.

<figure markdown>
  ![The timing graph and path tags: vertices, edges, Tag, Path](../../assets/figures/sta/sta-12-graph-tag-path.webp)
  <figcaption markdown="1">The top half is the graph; the bottom half is how several paths coexist on one vertex.</figcaption>
</figure>

- **Vertices and edges**: `Graph` holds `vertices` and `edges`; each pin is a vertex and a bidirectional pin splits into an input and an output vertex; gate edges are cell arcs (one input-to-output delay relation), wire edges are net arcs (the delay along a wire segment), and each edge carries a `TimingArcSet` → `TimingArc` (`from_rf` / `to_rf` / `sense`) — positive for buffers, negative for inverters, only the selected input for a mux.
- **Path tags**: several arrival times can coexist on one vertex and a `Tag` keeps them apart. A tag is the four-tuple `scene` (one corner paired with one mode) + `clock` + `rf` (rise/fall) + `min/max`, unique across the design, so each tag owns one `Path` per vertex.
- **`Path` stays deliberately tiny**: `arrival_`, `required_`, and a predecessor pointer `prev_path_`; a whole path is recovered by walking back, never by copying the chain.
- **`ClkInfo` and `TagGroup`**: the former carries clock edge and propagation data (including the CRPR clock path), the latter aggregates tags and is built in bulk by `TagGroupBldr` through `tagMatchPath` / `setMatchPath` / `insertPath`.

The clock modes and the two directions, in one picture:

<figure markdown>
  ![The two clock modes, and the arrival / required directions](../../assets/figures/fig-sta-directions.svg)
  <figcaption markdown="1">Top: ideal versus propagated clock mode. Bottom: arrival forward, required backward. The strip at the bottom: slack is always their difference.</figcaption>
</figure>

- **Ideal (default)**: used before placement and routing, the clock network delay is discarded and skew is recorded as 0 — good for budgeting only;
- **Propagated**: used after placement and routing, the real delay from the clock source to the launch and capture flip-flop pins is accumulated, so $\text{clock skew}=t_{\text{capture}}-t_{\text{launch}}$ turns from an assumption into a measured quantity;
- **arrival (forward)**: each stage looks up its intrinsic delay from the previous stage's transition, giving the cascade "transition → delay → new transition" that accumulates to the capture end;
- **required (backward)**: starting at an output port or data pin, subtract stage by stage under the setup or hold constraint, all the way back to the same launch clock edge;
- **slack**: $\text{slack}=\text{required}-\text{arrival}$, both recorded relative to the launch clock edge.

<figure markdown>
  ![The four steps of static timing analysis](../../assets/figures/sta/sta-01-four-steps.webp)
  <figcaption markdown="1">STA runs no simulation: it reads the gate-level netlist, the timing library and the SDC, walks every path in the timing graph, and checks setup and hold one by one.</figcaption>
</figure>

- Input and modelling: the netlist gives connectivity, the `.lib` gives each arc its delay, the SDC gives clocks and input/output delays.
- Timing graph and paths: vertices are pins and edges are arcs, grouped by start point (input port or flip-flop) and end point, taking both the slowest and the fastest case.
- Setup and hold: $T_{\text{setup}}$ wants data stable before the edge, $T_{\text{hold}}$ wants it stable after; a negative slack is a violation.
- Report and converge: fix the worst path, re-run, until every slack is positive — it answers whether timing closes, not whether the logic is right.

## Setup and hold: two opposite deadlines

Setup and hold are two requirements the same flip-flop places on data, in opposite directions:

<figure markdown>
  ![Setup and hold windows](../../assets/figures/fig-setup-hold.svg)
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

That is pessimistic twice over: if the launch and capture clocks share a segment of the tree, that segment cannot simultaneously be slowest and fastest. CPPR (common path pessimism removal — Synopsys calls it CRPR; it hands back the pessimism that the shared clock segment was charged twice) credits the difference back:

$$\text{credit}=(\text{late}-\text{early})\big|_{\text{common path}}$$

AOCV (advanced OCV) and POCV (parametric OCV) are finer models: AOCV scales the derate with path depth and physical distance, while POCV treats delay as a random variable and sums statistically (mean plus variance). Different names, same purpose — be less conservative. Excess conservatism makes designs chase violations that do not exist.

The derivation, the CRPR credit formula, and where each generation applies are in [3.7 OCV: on-chip variation](../18-ocv.md).

<figure markdown>
  ![Timing signoff: positive slack in every corner](../../assets/figures/sta/sta-04-corner-pairs.webp)
  <figcaption markdown="1">Timing signoff reads the worst combination across all corners, never the typical case.</figcaption>
</figure>

- Setup fears slow (slow process, low voltage, hot), hold fears fast (fast process, high voltage, cold), and both must hold on the same parasitics.
- Negative slack is a violation, in ns or ps; $\text{setup slack}=(T+t_{\text{capture}}-t_{\text{launch}})-t_{\text{data}}-t_{\text{setup}}$.
- Three things easy to miss: OCV/AOCV/POCV modelling, the CPPR credit, and CRPR with SI (signal integrity: extra delay and noise caused by crosstalk).

## Next

Next, the reports: the three DRV thresholds, how to read OpenSTA's output, and which layer to fix a violation at — [3.3.2 DRVs, reports, and repairs](02-reports.md).

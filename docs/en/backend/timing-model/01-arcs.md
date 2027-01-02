---
title: "Timing models: arcs, tables, and paths"
description: "Where the six numbers of a cell arc come from, how large they are, what a path looks like as a circuit, and the three-step derivation from arcs to a top frequency."
---

# Timing models: arcs, tables, and paths

The last few chapters leaned on slack, but none of the delays inside slack are computed — they are **looked up**. This chapter fills that gap: a timing graph only says who connects to whom, and knowing how slow each edge is requires weights on the edges, which come from the timing model (DelayModel).

## One arc, one table

A cell arc (one input-to-output delay relation) returns six numbers: rising and falling, each with max_delay, min_delay, and slew (the transition time an edge needs to swing from low to high or back). On the ASIC side they come from Liberty's two-dimensional table — input transition time on one axis, output load capacitance on the other, with the delay at each intersection characterised by the vendor.

<figure markdown>
  ![The Liberty table and bilinear interpolation](../../assets/figures/sta/timing-model-01-liberty-lut.webp)
  <figcaption markdown="1">Each cell is a pair (input slew, output load).</figcaption>
</figure>

- The lookup is $\text{delay}=LUT[\text{input\_slew}][\text{output\_load}]$ — a LUT being the look-up table that stores vendor-characterised delays by slew and load, so a table read plus interpolation stands in for a formula: one row per slew, one column per load.
- Between grid points the value is bilinearly interpolated — twice along one axis, then once along the other.

- Two footnotes: the slower the input transition and the larger the load, the longer the delay; and replacing this table with a single linear formula systematically underestimates slow paths.

"Look it up in a table" only works because the timing graph holds no geometry at all: physical pins stay in OpenDB, and timing analysis reads nothing but libraries and parasitics.

<figure markdown>
  ![The timing graph stripped of physical pins](../../assets/figures/sta/timing-model-08-graph-network.webp)
  <figcaption markdown="1">Vertex and Edge carry no geometry; the physical detail stays behind the `Network` adapter.</figcaption>
</figure>

- **The physical world (OpenDB)**: `dbITerm` is an instance pin, with `dbMTerm` / `dbMPin` geometry underneath — the timing graph never sees them.
- **The `Network` adapter**: `vertexIndex(Pin*)` maps a physical pin to a vertex number and offers `vertexIndex(Cell)` and `childIterator()` upwards; plugging in a different netlist means reimplementing this adapter.
- **The timing graph**: `Vertex` holds only "pin pointer + `paths[]` + `slews[]`", `Edge` only "from / to + `TimingArcSet`", `TimingArc` only `from_rf` / `to_rf` / `sense` — no coordinates anywhere.
- **Search and delay**: a forward leveled BFS propagates arrival times; `findDelays` runs parallel BFS per `(scene, min/max)` to read Liberty / SPEF (standard parasitic exchange format, the post-routing RC text file); `deratedDelay` then uses the Tag's `dcalc_ap` to read `arcDelay`.
- So delay calculation reads only Liberty and SPEF, never physical geometry — geometry is compressed into RC earlier, during parasitic extraction.

## Measured: how big are these numbers

<figure markdown>
  ![DelayModel reading real Vivado timing data](../../assets/figures/sta/timing-model-02-measured-values.webp)
  <figcaption markdown="1">Numbers from one DelayModel::Vivado run (xc7a100tftg256-3).</figcaption>
</figure>

- Most LUT arcs sit near 0.097 ns, with about a quarter in the 0.21–0.25 ns range.
- Flip-flop clk→Q is 0.313–0.393 ns, plus a 0.027 ns setup.
- MUXF7 / MUXF8 have their own arcs; block RAM clk→out is about 1.846 ns.

- The magnitudes say it plainly: gate delay is hundreds of picoseconds, while block RAM and cross-layer interconnect are nanosecond class.

## What a path looks like as a circuit

Arcs and tables are abstractions. On silicon, a path is two flip-flops and the chain of gates between them.

<figure markdown>
  ![One timing path: DFF to logic to DFF](../../assets/figures/fig-timing-path.svg)
  <figcaption markdown="1">The launch DFF's `q` runs through two AND stages into the capture DFF's `d`.</figcaption>
</figure>

- The three delays are $t_{\text{clk}\rightarrow q}$, $t_1$ and $t_2$; add the capture flop's setup time and you have the period floor for this path.
- `x1` and `x2` are other fan-in — they do not change this path's delay, but every extra gate level adds another $t$, which is exactly the physical reason AOCV (advanced OCV: an on-chip-variation model that scales the pessimism factor by logic depth and physical distance) derates by logic depth.

<figure markdown>
  ![Timing propagating event by event: input flips at t0, n1 at t1, n2 at t2](../../assets/figures/sta/sta-02-event-propagation.webp)
  <figcaption markdown="1">Event by event: the input flips at t0, the cell delays place n1 at t1 and n2 at t2, and that arrival finally lands inside the flip-flop's setup window.</figcaption>
</figure>

- Each node flips at the upstream time plus its cell delay, and events scheduled for the same instant leave the queue in time order.
- The accumulated t2 is the data arrival time; its distance to the next clock edge decides the slack.
- STA just does that accumulation once over the graph, with no stimulus at all.

## From arcs to frequency: a three-step derivation

With a number on every arc, what remains is a fixed chain: weight every edge → propagate arrival times forward → propagate required times backward → subtract to get slack → turn slack into period and frequency.

<figure markdown>
  ![The five-step derivation from timing graph to frequency](../../assets/figures/sta/timing-model-03-derivation.webp)
  <figcaption markdown="1">Five steps</figcaption>
</figure>

- build the graph and weight the cell and net arcs; walk one path forward and accumulate arrival (0.313 + 0.13 + 0.50 + … up to 1.52 ns in the figure); compute required from the clock period and the setup constraint; subtract to get slack; then $T_{\min}=T_{\text{clk}}-\text{slack}$ and $f_{\max}=1/T_{\min}$ translate margin into frequency (about 1.92 GHz here).

<figure markdown>
  ![The geometry of slack and frequency](../../assets/figures/sta/timing-model-04-slack-geometry.webp)
  <figcaption markdown="1">The same period drawn on a timeline: the data must settle before the next clock edge, the setup window pushes that deadline earlier, and whatever is left unused is slack.</figcaption>
</figure>

- Shrink the period until the slack is consumed and you get $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ and $f_{\max}=1/T_{\min}$ — frequency is not a new quantity, it is slack written differently.

## Next

Once the model is built, ask whether it is right: miss one path and the tool still reports a pass — [3.8.2 When the model fails, and two clock modes](02-modes.md).

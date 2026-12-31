---
title: Timing Models - Where Delay Comes From
description: A timing graph only says who connects to whom; every delay number is looked up. One arc carries six values, Liberty gives the two-dimensional table with bilinear interpolation, and here is the chain from arcs to frequency and what happens when the model is wrong.
---

# Timing Models: Where Delay Comes From

The last few chapters leaned on slack, but none of the delays inside slack are computed — they are **looked up**. This chapter fills that gap: a timing graph only says who connects to whom, and knowing how slow each edge is requires weights on the edges, which come from the timing model (DelayModel).

## One arc, one table

A cell arc returns six numbers: rising and falling, each with max_delay, min_delay, and slew. On the ASIC side they come from Liberty's two-dimensional table — input transition time on one axis, output load capacitance on the other, with the delay at each intersection characterised by the vendor.

<figure markdown>
  ![The Liberty table and bilinear interpolation](../assets/figures/sta/timing-model-01-liberty-lut.webp)
  <figcaption markdown="1">Each cell of the table corresponds to a pair (input transition time, output load), so a lookup is $\text{delay}=LUT[\text{input\_slew}][\text{output\_load}]$; between grid points the value is bilinearly interpolated — twice along one axis, then once along the other. Two footnotes: the slower the input transition and the larger the load, the longer the delay; and replacing this table with a single linear formula systematically underestimates slow paths.</figcaption>
</figure>

## Measured: how big are these numbers

<figure markdown>
  ![DelayModel reading real Vivado timing data](../assets/figures/sta/timing-model-02-measured-values.webp)
  <figcaption markdown="1">Measured values from one DelayModel::Vivado run (device xc7a100tftg256-3): most LUT arcs sit near 0.097 ns with about a quarter in the 0.21–0.25 ns range; flip-flop clk→Q is 0.313–0.393 ns with a 0.027 ns setup; MUXF7/MUXF8 have their own arcs; block RAM clk→out is about 1.846 ns. The magnitudes say it plainly: gate delay is hundreds of picoseconds, while block RAM and cross-layer interconnect are nanosecond class.</figcaption>
</figure>

## What a path looks like as a circuit

Arcs and tables are abstractions. On silicon, a path is two flip-flops and the chain of gates between them.

<figure markdown>
  ![One timing path: DFF to logic to DFF](../assets/figures/fig-timing-path.svg)
  <figcaption markdown="1">The launch DFF's `q` runs through two AND stages into the capture DFF's `d`. The three delays are $t_{\text{clk}\rightarrow q}$, $t_1$ and $t_2$; add the capture flop's setup time and you have the period floor for this path. `x1` and `x2` are other fan-in — they do not change this path's delay, but every extra gate level adds another $t$, which is exactly the physical reason AOCV derates by logic depth.</figcaption>
</figure>

<figure markdown>
  ![Timing propagating event by event: input flips at t0, n1 at t1, n2 at t2](../assets/figures/sta/sta-02-event-propagation.webp)
  <figcaption markdown="1">Event by event: the input flips at t0, the cell delays place n1 at t1 and n2 at t2, and that arrival finally lands inside the flip-flop's setup window.</figcaption>
</figure>

- Each node flips at the upstream time plus its cell delay, and events scheduled for the same instant leave the queue in time order.
- The accumulated t2 is the data arrival time; its distance to the next clock edge decides the slack.
- STA just does that accumulation once over the graph, with no stimulus at all.

## From arcs to frequency: a three-step derivation

With a number on every arc, what remains is a fixed chain: weight every edge → propagate arrival times forward → propagate required times backward → subtract to get slack → turn slack into period and frequency.

<figure markdown>
  ![The five-step derivation from timing graph to frequency](../assets/figures/sta/timing-model-03-derivation.webp)
  <figcaption markdown="1">Five steps: build the graph and weight the cell and net arcs; walk one path forward and accumulate arrival (0.313 + 0.13 + 0.50 + … up to 1.52 ns in the figure); compute required from the clock period and the setup constraint; subtract to get slack; then $T_{\min}=T_{\text{clk}}-\text{slack}$ and $f_{\max}=1/T_{\min}$ translate margin into frequency (about 1.92 GHz here).</figcaption>
</figure>

<figure markdown>
  ![The geometry of slack and frequency](../assets/figures/sta/timing-model-04-slack-geometry.webp)
  <figcaption markdown="1">The same period drawn on a timeline: the data must settle before the next clock edge, the setup window pushes that deadline earlier, and whatever is left unused is slack. Shrink the period until the slack is consumed and you get $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ and $f_{\max}=1/T_{\min}$ — frequency is not a new quantity, it is slack written differently.</figcaption>
</figure>

## When the model is wrong, the frequency is fiction

<figure markdown>
  ![A missing model producing a fake frequency](../assets/figures/sta/timing-model-05-false-frequency.webp)
  <figcaption markdown="1">One MMCM drives two outputs at 83.33 MHz and 166.67 MHz: if the model covers only one domain, or misses the 6 ns path that crosses between them entirely, the tool still prints "timing met" while the hardware reads the wrong ROM contents. A tool only says "met" for the paths its model covers — the credibility of the frequency never exceeds the credibility of the model.</figcaption>
</figure>

## Two clock modes and edge pairing

The arcs provide the delays; one thing is still missing — which clock edge to start from and which edge to compare against.

<figure markdown>
  ![Timing propagation: clocks, arrival times, required times](../assets/figures/sta/timing-model-06-clock-modes.webp)
  <figcaption markdown="1">The timing propagation figure: two clock modes above, two propagation directions below.

  - The upper half contrasts two clock modes: Ideal (the default, used before place and route) discards clock network delay and records skew as zero.
  - Propagated (used after place and route) folds the real delay from the clock source to the launch and capture flip-flops' pins into the arithmetic, so $\text{clock skew}=t_{d,\text{capture}}-t_{d,\text{launch}}$ becomes a measured quantity.
  - The lower half shows the two directions: arrival propagated forward (each stage looks up its intrinsic delay using the previous stage's transition, forming a "transition → delay → new transition" cascade) and required propagated backward (starting from output ports or data pins and subtracting setup or hold constraints stage by stage).
  - At the bottom $\text{slack}=\text{required}-\text{arrival}$, with both measured relative to the launch clock edge.
  </figcaption>
</figure>

<figure markdown>
  ![Setup and hold checks: edge pairs, budget, and multicycle](../assets/figures/sta/timing-model-07-edge-pairs.webp)
  <figcaption markdown="1">Setup and hold checks: the edge pair, the budget, and multicycle paths.

  - The check is essentially "find the closest pair of valid edges for each endpoint": with one clock, the launch edge sits at 0 and the capture edge at the period, one cycle apart.
  - The setup budget is the period minus uncertainty, the test is $\text{slack}=\text{required}-\text{arrival}$, and it asks whether the data is stable before the capture edge.
  - Hold runs the other way, $\text{slack}=\text{arrival}-\text{required}$, asking whether the data arrives too early.
  - At the bottom, `set_multicycle_path N` moves the setup capture edge $N-1$ cycles later, leaves hold unchanged by default, and with an explicit `-hold` moves the hold capture edge $N$ cycles earlier; the path report shows `launch_edge`, `capture_edge`, `clock_skew`, and `multicycle` directly, so you can see how many cycles the path was given.
  </figcaption>
</figure>

## reticle's timing model: one interface, three implementations

The numbers earlier in this chapter come from Liberty tables. The Rust implementation described in part 4 abstracts the same job behind a much narrower interface: the timing graph only traverses, and every delay is queried from the model.

<figure markdown>
  ![Where the timing model sits in the reticle flow](../assets/figures/reticle/reticle-23-timing-model-position.webp)
  <figcaption markdown="1">Where the timing model sits in the reticle flow, from the post-synthesis netlist to frequency.

  - Starting from the post-synthesis netlist: build the timing graph (nodes are pins, edges are cell arcs and net arcs) — at this point the edges carry connectivity only, no delay numbers.
  - Query DelayModel for each arc to get rising/falling × max/min plus slew, producing a weighted timing graph.
  - STA then propagates arrival times forward and required times backward to obtain slack and $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$, $f_{\max}=1/T_{\min}$.
  - Footnote: without a timing model the graph only says who connects to whom, and neither delay nor frequency can be produced.
  </figcaption>
</figure>

<figure markdown>
  ![The DelayModel interface answers only four questions](../assets/figures/reticle/reticle-24-delaymodel-interface.webp)
  <figcaption markdown="1">The DelayModel interface answers only four questions and knows no graph topology.

  - The interface is deliberately narrow: cell_arc (cell type, input pin, output pin, input slew, output load → rising/falling max, min, slew), net_arc (net and load → max_delay, min_delay), pin_capacitance (capacitance that affects the driver's delay), and constraint (flip-flop → setup, hold).
  - The model does not know the graph topology, it is only queried; traversal belongs to STA, numbers belong to the model.
  - The footnote: UnitModel, LibertyModel, and FpgaModel all implement these four queries.
  </figcaption>
</figure>

One cell arc's return value, in numbers, is six values:

<figure markdown>
  ![The delay parameters each arc carries](../assets/figures/reticle/reticle-25-arc-delay-params.webp)
  <figcaption markdown="1">What one cell arc's return value carries: six numbers in two columns, plus chained propagation.

  - One cell arc's return value splits into two columns: rising max_delay 0.313 ns, min_delay 0.201 ns, slew 0.045 ns; falling 0.297 ns, 0.188 ns, 0.041 ns.
  - The lower half shows chained propagation — cell A's output slew becomes cell B's input slew, so delay → slew → next delay forms a chain of dependencies.
  - The footnote explains the split into max/min (setup walks the slowest path, hold the fastest) and into rising/falling (pull-up and pull-down may not be symmetric, so single-edge modelling misses violations).
  </figcaption>
</figure>

One interface, three implementations, with accuracy rising step by step:

<figure markdown>
  ![Three implementations and their accuracy tiers](../assets/figures/reticle/reticle-26-three-models.webp)
  <figcaption markdown="1">One interface, three implementations: how UnitModel, LibertyModel, and FpgaModel each get delay.

  - UnitModel sets cell arc delay to 1 and net arc delay to 0 — hand-checkable but not the real device, used for unit tests or when no process library exists.
  - LibertyModel reads the `.lib` two-dimensional table (axes are input transition time and output load) and bilinearly interpolates delay and output slew, the ASIC path.
  - FpgaModel indexes by primitive (SB_LUT4, TRELLIS_FF, MUXF7/MUXF8, BRAM) and falls back to UnitModel for primitives outside the table, where the numbers in placeholders are placeholders, not characterisation data.
  - The lower you go, the closer to real silicon and the more it depends on process data.
  </figcaption>
</figure>

Back to the sentence this chapter opened with: every delay is looked up. Whom you ask, what shape of table you ask for, and what you degrade to when there is no table — that is the model's business; and the credibility of the model is the credibility of the frequency.

## Next

The timing model gives nominal values, and real silicon adds variation on top: see [3.7 OCV - On-Chip Variation](18-ocv.md). The RC the model consumes comes from geometry: see [3.6 Parasitic Extraction (PEX)](17-pex.md).

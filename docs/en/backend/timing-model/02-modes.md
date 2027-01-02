---
title: "When the model fails, and two clock modes"
description: "How a missing model makes the frequency fiction, how the two clock modes and edge pairing are handled, and the trade-off behind reticle's one interface with three implementations."
---

# When the model fails, and two clock modes

A model is only as good as what it covers: miss one path and the frequency is fiction. This page looks at what happens when the model is wrong, how the two clock modes are handled, and one interface with three implementations.

## When the model is wrong, the frequency is fiction

<figure markdown>
  ![A missing model producing a fake frequency](../../assets/figures/sta/timing-model-05-false-frequency.webp)
  <figcaption markdown="1">One MMCM drives two outputs at 83.33 MHz and 166.67 MHz: if the model covers only one domain, or misses the 6 ns path that crosses between them entirely, the tool still prints "timing met" while the hardware reads the wrong ROM contents.</figcaption>
</figure>

- A tool only says "met" for the paths its model covers — the credibility of the frequency never exceeds the credibility of the model.

## Two clock modes and edge pairing

The arcs provide the delays; one thing is still missing — which clock edge to start from and which edge to compare against.

<figure markdown>
  ![Timing propagation: clocks, arrival times, required times](../../assets/figures/sta/timing-model-06-clock-modes.webp)
  <figcaption markdown="1">The timing propagation figure: two clock modes above, two propagation directions below.</figcaption>
</figure>

- The upper half contrasts two clock modes: Ideal (the default, used before place and route) discards clock network delay and records skew as zero.
- Propagated (used after place and route) folds the real delay from the clock source to the launch and capture flip-flops' pins into the arithmetic, so $\text{clock skew}=t_{d,\text{capture}}-t_{d,\text{launch}}$ becomes a measured quantity.
- The lower half shows the two directions: arrival propagated forward (each stage looks up its intrinsic delay using the previous stage's transition, forming a "transition → delay → new transition" cascade) and required propagated backward (starting from output ports or data pins and subtracting setup or hold constraints stage by stage).
- At the bottom $\text{slack}=\text{required}-\text{arrival}$, with both measured relative to the launch clock edge.

<figure markdown>
  ![Setup and hold checks: edge pairs, budget, and multicycle](../../assets/figures/sta/timing-model-07-edge-pairs.webp)
  <figcaption markdown="1">Setup and hold checks: the edge pair, the budget, and multicycle paths.</figcaption>
</figure>

- The check is essentially "find the closest pair of valid edges for each endpoint": with one clock, the launch edge sits at 0 and the capture edge at the period, one cycle apart.
- The setup budget is the period minus uncertainty, the test is $\text{slack}=\text{required}-\text{arrival}$, and it asks whether the data is stable before the capture edge.
- Hold runs the other way, $\text{slack}=\text{arrival}-\text{required}$, asking whether the data arrives too early.
- At the bottom, `set_multicycle_path N` moves the setup capture edge $N-1$ cycles later, leaves hold unchanged by default, and with an explicit `-hold` moves the hold capture edge $N$ cycles earlier; the path report shows `launch_edge`, `capture_edge`, `clock_skew`, and `multicycle` directly, so you can see how many cycles the path was given.

## reticle's timing model: one interface, three implementations

The numbers earlier in this chapter come from Liberty tables. The Rust implementation described in part 4 abstracts the same job behind a much narrower interface: the timing graph only traverses, and every delay is queried from the model.

<figure markdown>
  ![Where the timing model sits in the reticle flow](../../assets/figures/reticle/reticle-23-timing-model-position.webp)
  <figcaption markdown="1">Where the timing model sits in the reticle flow, from the post-synthesis netlist to frequency.</figcaption>
</figure>

- Starting from the post-synthesis netlist: build the timing graph (nodes are pins, edges are cell arcs and net arcs) — at this point the edges carry connectivity only, no delay numbers.
- Query DelayModel for each arc to get rising/falling × max/min plus slew, producing a weighted timing graph.
- STA then propagates arrival times forward and required times backward to obtain slack and $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$, $f_{\max}=1/T_{\min}$.
- Footnote: without a timing model the graph only says who connects to whom, and neither delay nor frequency can be produced.

<figure markdown>
  ![The DelayModel interface answers only four questions](../../assets/figures/reticle/reticle-24-delaymodel-interface.webp)
  <figcaption markdown="1">The DelayModel interface answers only four questions and knows no graph topology.</figcaption>
</figure>

- The interface is deliberately narrow: cell_arc (cell type, input pin, output pin, input slew, output load → rising/falling max, min, slew), net_arc (net and load → max_delay, min_delay), pin_capacitance (capacitance that affects the driver's delay), and constraint (flip-flop → setup, hold).
- The model does not know the graph topology, it is only queried; traversal belongs to STA, numbers belong to the model.
- The footnote: UnitModel, LibertyModel, and FpgaModel all implement these four queries.

One cell arc's return value, in numbers, is six values:

<figure markdown>
  ![The delay parameters each arc carries](../../assets/figures/reticle/reticle-25-arc-delay-params.webp)
  <figcaption markdown="1">What one cell arc's return value carries: six numbers in two columns, plus chained propagation.</figcaption>
</figure>

- One cell arc's return value splits into two columns: rising max_delay 0.313 ns, min_delay 0.201 ns, slew 0.045 ns; falling 0.297 ns, 0.188 ns, 0.041 ns.
- The lower half shows chained propagation — cell A's output slew becomes cell B's input slew, so delay → slew → next delay forms a chain of dependencies.
- The footnote explains the split into max/min (setup walks the slowest path, hold the fastest) and into rising/falling (pull-up and pull-down may not be symmetric, so single-edge modelling misses violations).

One interface, three implementations, with accuracy rising step by step:

<figure markdown>
  ![Three implementations and their accuracy tiers](../../assets/figures/reticle/reticle-26-three-models.webp)
  <figcaption markdown="1">One interface, three implementations: how UnitModel, LibertyModel, and FpgaModel each get delay.</figcaption>
</figure>

- UnitModel sets $\text{cell arc delay} = 1$ and $\text{net arc delay} = 0$ — hand-checkable but not the real device, used for unit tests or when no process library exists.
- LibertyModel reads the `.lib` two-dimensional table (axes are input transition time and output load) and bilinearly interpolates delay and output slew, the ASIC path.
- FpgaModel targets an FPGA (field-programmable gate array) and indexes by primitive (a fixed hardware block the device provides: SB_LUT4, TRELLIS_FF, MUXF7/MUXF8, BRAM), falling back to UnitModel for primitives outside the table, where the numbers in placeholders are placeholders, not characterisation data.
- The lower you go, the closer to real silicon and the more it depends on process data.

Back to the sentence this chapter opened with: every delay is looked up. Whom you ask, what shape of table you ask for, and what you degrade to when there is no table — that is the model's business; and the credibility of the model is the credibility of the frequency.

## Next

The timing model gives nominal values, and real silicon adds variation on top: see [3.7 OCV - On-Chip Variation](../18-ocv.md). The RC the model consumes comes from geometry: see [3.6 Parasitic Extraction (PEX)](../17-pex.md).

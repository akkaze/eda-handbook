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
  <figcaption>Each cell of the table corresponds to a pair (input transition time, output load), so a lookup is $\text{delay}=LUT[\text{input\_slew}][\text{output\_load}]$; between grid points the value is bilinearly interpolated — twice along one axis, then once along the other. Two footnotes: the slower the input transition and the larger the load, the longer the delay; and replacing this table with a single linear formula systematically underestimates slow paths.</figcaption>
</figure>

## Measured: how big are these numbers

<figure markdown>
  ![DelayModel reading real Vivado timing data](../assets/figures/sta/timing-model-02-measured-values.webp)
  <figcaption>Measured values from one DelayModel::Vivado run (device xc7a100tftg256-3): most LUT arcs sit near 0.097 ns with about a quarter in the 0.21–0.25 ns range; flip-flop clk→Q is 0.313–0.393 ns with a 0.027 ns setup; MUXF7/MUXF8 have their own arcs; block RAM clk→out is about 1.846 ns. The magnitudes say it plainly: gate delay is hundreds of picoseconds, while block RAM and cross-layer interconnect are nanosecond class.</figcaption>
</figure>

## From arcs to frequency: a three-step derivation

With a number on every arc, what remains is a fixed chain: weight every edge → propagate arrival times forward → propagate required times backward → subtract to get slack → turn slack into period and frequency.

<figure markdown>
  ![The five-step derivation from timing graph to frequency](../assets/figures/sta/timing-model-03-derivation.webp)
  <figcaption>Five steps: build the graph and weight the cell and net arcs; walk one path forward and accumulate arrival (0.313 + 0.13 + 0.50 + … up to 1.52 ns in the figure); compute required from the clock period and the setup constraint; subtract to get slack; then $T_{\min}=T_{\text{clk}}-\text{slack}$ and $f_{\max}=1/T_{\min}$ translate margin into frequency (about 1.92 GHz here).</figcaption>
</figure>

<figure markdown>
  ![The geometry of slack and frequency](../assets/figures/sta/timing-model-04-slack-geometry.webp)
  <figcaption>The same period drawn on a timeline: the data must settle before the next clock edge, the setup window pushes that deadline earlier, and whatever is left unused is slack. Shrink the period until the slack is consumed and you get $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ and $f_{\max}=1/T_{\min}$ — frequency is not a new quantity, it is slack written differently.</figcaption>
</figure>

## When the model is wrong, the frequency is fiction

<figure markdown>
  ![A missing model producing a fake frequency](../assets/figures/sta/timing-model-05-false-frequency.webp)
  <figcaption>One MMCM drives two outputs at 83.33 MHz and 166.67 MHz: if the model covers only one domain, or misses the 6 ns path that crosses between them entirely, the tool still prints "timing met" while the hardware reads the wrong ROM contents. A tool only says "met" for the paths its model covers — the credibility of the frequency never exceeds the credibility of the model.</figcaption>
</figure>

## Next

The timing model gives nominal values, and real silicon adds variation on top: see [3.7 OCV - On-Chip Variation](18-ocv.md). The RC the model consumes comes from geometry: see [3.6 Parasitic Extraction (PEX)](17-pex.md).

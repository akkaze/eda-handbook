---
title: "nextpnr: resources and clocks"
description: "How much of the device four lines of RTL takes, why clock resources must go through a BUFG, how nextpnr builds its clock tree, and where MMCMs and clock domains land in the tool."
---

# nextpnr: resources and clocks

Back to the device: how much logic this takes, how clock resources get buffered, and how the clock tree and MMCMs are built inside the tool.

## How much of the device does this use

An iCE40 HX8K has 7680 logic cells, 32 blocks of 4 kbit BRAM, and a few PLLs. This handbook's `and_or` synthesizes to two or three LUT4s plus one flip-flop, against a denominator of 7680, so the log will show utilization close to 0%.

!!! tip "Why it barely uses any resources"
    Four lines of RTL describe one 5-input combinational function plus a flip-flop. Five inputs do not fit in one LUT4, so it needs at least two LUT levels — and that is the end of it. With 7680 logic cells the device could hold thousands of such modules. To see what "actually full" looks like, read the utilization and timing reports for a RISC-V soft core such as picorv32.

## Clock resources and automatic buffer insertion

We said above that an FPGA's clock network is manufactured in advance. This section looks at which primitives it is built from, and at when nextpnr inserts buffers for you — every one of these primitives is a fixed resource already present in the device, so the tool only selects and places, it never creates.

<figure markdown>
  ![FPGA buffer primitives: BUFG / BUFR / BUFCE / IOB](../../assets/figures/fpga-clock/fpga-clock-01-primitives.webp)
  <figcaption markdown="1">Four primitives, four reaches.</figcaption>
</figure>

- BUFG: global clock buffer, symmetric paths and the smallest skew, but only a few exist.
- BUFR (regional clock buffer): covers its own bank or the neighbouring region, saving BUFG resources.
- BUFCE: adds an enable, so the clock can be switched dynamically and downstream flip-flops stop toggling.
- IOB: sits at the pin boundary, connecting internal logic to a device pin.

With a BUFCE-style primitive available, gating on an FPGA should not be built out of lookup tables: an AND gate made from a LUT introduces unpredictable delay and glitches, and turns one clock into a crowd of local clock networks.

<figure markdown>
  ![How gating is implemented on an FPGA](../../assets/figures/fpga-clock/fpga-clock-02-gating-on-fpga.webp)
  <figcaption markdown="1">On the left, the discouraged approach — gating the clock with a LUT-based AND gate; on the right, the recommended one — driving CE into a BUFGCE, which then feeds the downstream flip-flops.</figcaption>
</figure>

- The three steps in between are the toolchain's division of labour: synthesis recognises mutually exclusive enables and inserts a clock enable, place and route puts the BUFGCE (a BUFG with a clock enable) onto the global clock network, and static timing analysis checks the CE port as part of the clock path.
- The checklist: the enable must meet setup and hold, one clock domain should share one gating point where possible, and an ordinary signal must not drive several gating cells to form a clock tree.

Buffers are not only a clock matter. During routing, nextpnr inserts them by itself:

<figure markdown>
  ![Automatic buffer insertion in nextpnr](../../assets/figures/fpga-clock/fpga-clock-03-auto-buffer-loop.webp)
  <figcaption markdown="1">The timing-driven place-and-route loop.</figcaption>
</figure>

- placement → routing → the timing analyser evaluating setup and hold.
- If the target is met, routing is done; otherwise automatic buffer insertion takes over.
- Identify the critical path, insert buffers on long wires or high-fanout nodes, re-evaluate timing, and go round again.

- The `--tmg-ripup` note at the bottom right enables rip-up and re-route for another optimization pass.

<figure markdown>
  !["Automatic" happens in three places](../../assets/figures/fpga-clock/fpga-clock-04-automation-stages.webp)
  <figcaption markdown="1">Three automatic behaviours</figcaption>
</figure>

- at packing time, I/O buffers are inserted for top-level ports (bypass with `--no-iobs` or `--out-of-context`); during routing, an over-delayed long wire or high-fanout net gets several buffers inserted automatically; during clock handling, a clock signal is promoted to BUFG or BUFR and its placement arranged.

- None of the three asks the user to instantiate a buffer.

<figure markdown>
  ![Automatic insertion versus architecture primitives](../../assets/figures/fpga-clock/fpga-clock-05-select-not-create.webp)
  <figcaption markdown="1">The tool picks from the existing library.</figcaption>
</figure>

- BUFG, BUFHCE (a horizontal clock buffer), BUFCE, IOB, and BUFR are fixed resources with fixed counts.
- The tool picks one and places it where its drive range fits — it does not sprinkle generic buffers onto arbitrary logic paths.

So do not go looking for whoever inserted a buffer when reading the log: the buffers that appear after a `--freq` failure were added by the tool. The usual way to intervene is to change the constraint or the device; manual instantiation of primitives is reserved for special cases.

## How the tool builds the clock tree

A clock is not an ordinary net, and the tool runs a separate pipeline for it.

<figure markdown>
  ![The clock tree pipeline](../../assets/figures/fpga-clock/fpga-clock-10-clock-pipeline.webp)
  <figcaption markdown="1">Five steps in a row</figcaption>
</figure>

- fanout analysis, then the threshold decision on inserting a buffer (unpacked in the next figure), then the resource check ($\text{used\_bufg}<\text{available\_bufg}$); once it passes, the router steers those buffers onto the global clock network (`RouteOptions::network=GlobalClock`), and finally STA (static timing analysis) computes real clock delay in propagated mode instead of assuming the clock arrives instantly.

<figure markdown>
  ![Fanout analysis: counting clock pins](../../assets/figures/fpga-clock/fpga-clock-11-fanout-analysis.webp)
  <figcaption markdown="1">Fanout is not "how many wires are attached" but "how many clock pins are attached": the clock pin of an 8-bit register contributes 8, so $\text{fanout}=1+8+1=10$.</figcaption>
</figure>

- The table gives the verdict — `clk_a` with fanout 10 gets a buffer, `clk_b` with fanout 3 does not, and `clk_mmcm` with fanout 1 still does, because its target is an MMCM input (forced).

<figure markdown>
  ![Checking global buffer resources](../../assets/figures/fpga-clock/fpga-clock-12-bufg-resource-check.webp)
  <figcaption markdown="1">After deciding to insert, resources must allow it: $\text{available\_bufg}=32$ with $\text{used\_bufg}=4$ passes; asking for a 33rd overruns the limit and the tool raises a `NO_GLOBAL_BUFFER` warning.</figcaption>
</figure>

- Note it does not quietly fall back to ordinary fabric routing — that would demote a global clock to a local network and let both skew and timing run away; the only exits are fewer clock domains or a larger device.

## MMCMs and clock domains

The clock may also come out of an MMCM (mixed-mode clock manager, the on-chip block that multiplies and phase-shifts clocks)/PLL, which adds a few more segments to the path.

<figure markdown>
  ![The full MMCM/PLL clock path](../../assets/figures/fpga-clock/fpga-clock-13-mmcm-path.webp)
  <figcaption markdown="1">Input side: `clk_in` goes through a BUFG before CLKIN.</figcaption>
</figure>

- Output side: CLKOUT0 and CLKOUT1 each pass through their own BUFG before reaching the global network.
- Feedback side: the CLKFBOUT to CLKFBIN segment gets no BUFG and stays direct — that path exists to align phase, and a buffer in it would only misestimate the phase.
- The table below maps all three paths to what is (not) inserted.

<figure markdown>
  ![Related and unrelated clocks](../../assets/figures/fpga-clock/fpga-clock-14-related-clocks.webp)
  <figcaption markdown="1">Two outputs of the same MMCM (83.33 MHz and 166.67 MHz in the figure) differ in frequency but have a fixed phase relationship: they are related clocks, so paths between them are checked as ordinary setup/hold.</figcaption>
</figure>

- Outputs of different MMCMs have no fixed phase relationship — unrelated clocks — and the tool neither can nor should time them as one clock, so they are handed to CDC analysis instead.

## Next

The flow works, but your machine may not have all the tools yet. [5.1 Setting up the environment](../../labs/15-setup.md) installs Yosys, nextpnr, OpenROAD, and KLayout in one pass and gives you a self-check script so you can confirm your versions match this handbook's.

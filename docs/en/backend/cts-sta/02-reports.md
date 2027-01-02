---
title: "DRVs, reports, and repairs"
description: "What the three DRV classes mean, what each line of the OpenSTA block is telling you, which layer a repair belongs to, and what a buffer costs."
---

# DRVs, reports, and repairs

A report you cannot read usually means the three hard thresholds were never checked. This page starts from DRVs, reads a real report, and then looks at which layer a repair belongs to.

## DRV: check these three first

A design rule violation (DRV) is not a functional error, but it breaks the assumptions of the timing model:

| DRV | Meaning | Typical cause |
| --- | --- | --- |
| max_transition | edges may not be too slow | weak driver, excessive fanout |
| max_capacitance | total load on one output is capped | too many inputs on one net |
| max_fanout | instances driven by one output is capped | reset/enable signals spread too wide |

DRVs usually show up inside timing reports (`-fields` prints slew and cap — edge transition time and load capacitance respectively), and `report_check_types -violators` lists every limit exceeded at once. Fixing DRVs often fixes timing for free: insert buffers, split loads, upsize drivers — the same three moves improve edges and delay together.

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

## Behind the report: how Sta is assembled and updated

`report_checks` is only a shell; behind it sits OpenSTA's `Sta` object, the single control entry that assembles the netlist, the timing graph, the SDC, the search engine, and the delay calculation.

<figure markdown>
  ![How Sta is assembled: StaState plus makeComponents()](../../assets/figures/sta/sta-10-components.webp)
  <figcaption markdown="1">`Sta` derives from `StaState`, and `makeComponents()` installs the six components in dependency order.</figcaption>
</figure>

- `StaState` holds nothing but component pointers: `network_` / `graph_` / `sdc_` / `search_` / `dcalc_` / `parasitics_`.
- `Sta::makeComponents()` assembles them in dependency order — Network → Graph → Sdc → Search → Dcalc → Parasitics; every `make*Component()` is virtual, so a derived class can replace any one of them.
- `Network` is an abstract adapter: an external netlist inherits it and plugs in without copying data. Every Tcl command forwards to `Sta`, which dispatches.

Once assembled, the time saver is incremental update: when one quantity changes, only the paths that depend on it are invalidated.

<figure markdown>
  ![Observer-driven incremental update](../../assets/figures/sta/sta-11-observer-update.webp)
  <figcaption markdown="1">After `updateTiming()`, the three observers hand their invalidation range to the search engine.</figcaption>
</figure>

- `StaDelayCalcObserver`: `delayChangedFrom` → `requiredInvalid` — a changed arc delay invalidates the affected required times.
- `StaSimObserver`: `valueChangeAfter` → invalid delays and arrivals — a changed input only re-propagates that stretch.
- `StaLevelizeObserver`: `levelsChangedBefore` → search invalid — the search is re-levelled only when the levels really moved.
- The result is local recomputation rather than a full rerun: resizing one cell or adding one wire does not recompute the whole chip.

## Ways to repair a violation

| Move | Effect | Cost |
| --- | --- | --- |
| Lower the frequency | larger required, removes setup violations outright | lost performance, a requirements change |
| Add pipelining | cuts a long combinational path in two | extra registers and cycles |
| Resize / swap to LVT cells (low-Vt: a lower threshold makes the cell faster, at the price of leakage) | shorter delay, sharper edges | more area and leakage |
| Insert buffers | breaks long wires, strengthens drive | area and power, possibly new skew |
| Shorten physical distance | place related cells closer | limited by the floorplan |
| Reduce fanout | split a high-fanout net | more instances |

Repairing a violation is always a trade between performance, area, and power. Nothing is free.

## Buffers: drive strength and fixing violations

The "insert buffers" row in that table is the one that comes up most often, yet what it changes is not how long the path is but how much capacitance the driver sees and how steep the edge becomes.

<figure markdown>
  ![Drive strength: making the edge steeper](../../assets/figures/clock/clock-fix-01-drive-strength.webp)
  <figcaption markdown="1">With the load capacitance fixed, a larger drive current charges and discharges faster: a weak driver shows a long transition time $t_r$, a strong driver a short one.</figcaption>
</figure>

- The lower half uses three inverter stages to show progressive scaling — small front stage, large back stage, output current growing stage by stage, which steepens the edge and pulls down both the input transition time and the delay of the next stage.

<figure markdown>
  ![What buffers can and cannot fix](../../assets/figures/clock/clock-fix-02-what-buffers-fix.webp)
  <figcaption markdown="1">Four things a buffer does fix.</figcaption>
</figure>

- Excessive fanout: the driver now feeds one input instead of many.
- An isolated load: the buffer restores the drive.
- A long wire with too slow an edge: progressive scaling steepens it.
- Excessive clock skew: a symmetric network brings branch arrivals together.

- The right column is what it cannot fix: too many levels of logic, asynchronous clock crossings, hold violations (the data moves too fast, which needs added delay, not added drive), and the area and power budget — every buffer costs both.

The judgement line at the bottom is worth remembering: first decide whether the violation comes from load and skew, or from logic structure and clock domains. Buffers help with the former; only restructuring helps with the latter.

## Next

The price of a repair lands on power and on the clock — [3.3.3 Gating, clock trees, and slack](03-clocks.md).

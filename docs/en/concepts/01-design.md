---
title: "Concepts: design and timing"
description: "The design and timing entries: RTL, netlist, standard cell, AIG and technology mapping, LEC, plus clock and setup/hold, arrival/required/slack, corners, OCV and CPPR, and Liberty."
---

# Concepts: design and timing

This is the lookup page of the handbook: every term that appears across the chapters, collected in one place, each entry written as **what it is → formula → diagram (optional) → where it bites**. It does not replace the chapters; it is what you open when reading a report, watching a log, or arguing with a colleague about a definition.

Entries follow the flow: netlist and timing first, physical implementation in the middle, verification and signoff at the end. Every example still uses the same four lines of RTL: `y = (a & b) | (~c & d)`, `q <= y`.

## Design and netlist

### RTL (register transfer level)

**What it is**: a way of describing a circuit as registers plus combinational logic between them, updated only on a clock edge. RTL describes **behaviour**, not structure, which is why the same RTL can become an area-optimized or a speed-optimized netlist.

**Formula** (the synchronous update):

$$
q_{n+1} = f\big(q_n,\; x_n\big), \qquad \text{applied only when } \mathrm{clk} \uparrow
$$

**Where it bites**: what you can write is not what you can synthesize. `#10` delays, `initial`, `$display`, and `while` loops belong to simulation semantics.

### Netlist

**What it is**: the wiring list of a circuit — which cell instances exist, and which pin of each instance connects to which net. RTL is human intent; the netlist is the concrete circuit a tool produced.

**Formula** (three counts that synthesis, extraction, and LVS (layout versus schematic) all care about):

$$
\text{cells} = |\{\text{instance}\}|, \quad
\text{nets} = |\{\text{net}\}|, \quad
\text{pins} = \sum_{c} |\text{pins}(c)|
$$

<figure markdown>
  ![RTL to netlist](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">Four lines of RTL become five standard cells; that netlist stays alive all the way to GDS.</figcaption>
</figure>

**Where it bites**: wires in a netlist are ideal — no length, no resistance — so timing at this stage is always optimistic.

### Standard cell

**What it is**: a pre-designed logic gate or flip-flop from a technology library, with uniform row height, widths on a site grid, and power rails aligned so cells tile like Lego blocks. The trailing digit is drive strength: `nand2_1` is minimum, `nand2_4` is four times stronger.

**Formula** (area and utilization):

$$
A_{core} \;\ge\; \frac{\sum_i A_{cell,i}}{\mathrm{utilization}}
$$

**Where it bites**: different drive strengths of the same gate can differ by 4× in area and 2× in delay. Most timing-closure effort goes into swapping drive strengths.

### AIG and technology mapping

**What it is**: AIG (And-Inverter Graph) is the internal representation during synthesis: only two-input AND nodes and inverting edges. Any logic fits — OR is "AND of the inverted inputs, then invert". Technology mapping matches subgraphs of the AIG to cells that actually exist in the library.

**Formula**:

$$
\mathrm{OR}(x,y) = \lnot(\lnot x \cdot \lnot y)
$$

<figure markdown>
  ![AIG to NAND](../assets/figures/fig-aig-mapping.svg)
  <figcaption markdown="1">The library has no OR gate, but a NAND-NAND structure implements OR, and the mapper exploits exactly that.</figcaption>
</figure>

**Where it bites**: mapping targets either minimum area or minimum delay, never both. Change one script flag and the netlist structure changes completely.

### Logic equivalence checking (LEC)

**What it is**: a mathematical proof that two circuits behave identically, instead of trusting simulation vectors. Build a miter: tie the same inputs together, XOR the corresponding outputs, and ask a SAT (satisfiability) solver whether any input makes an XOR fire.

**Formula**:

$$
\mathrm{UNSAT}\Big(\text{miter}(C_{rtl},\, C_{net})\Big)
\;\Longleftrightarrow\;
C_{rtl} \equiv C_{net}
$$

**Where it bites**: equivalence depends on **initial-state assumptions**. If the reset sequence is not modelled, LEC may report "not equivalent" while the real problem is inconsistent assumptions.

## Timing

### Clock, flip-flop, setup and hold

**What it is**: a flip-flop samples its input on the active clock edge. Two deadlines surround that edge: data must be stable some time **before** it (setup), and stay stable some time **after** it (hold).

<figure markdown>
  ![setup and hold](../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">The red window is setup, the blue one is hold; data changing inside a window is a violation.</figcaption>
</figure>

**Formula** (single-cycle constraint):

$$
T_{clk} \;\ge\; T_{clk2q} + T_{logic} + T_{setup} - T_{skew}
$$

**Where it bites**: setup violations are worst at the slow corner (SS) and can be fixed by lowering the clock; hold violations are worst at the fast corner (FF) and cannot — they need added delay or rerouting.

### arrival, required, slack

**What it is**: when a signal actually arrives (arrival), the latest moment it is allowed to arrive (required), and the difference (slack). $\text{slack} \ge 0$ means the path passes.

**Formula**:

$$
\mathrm{slack} = \mathrm{required} - \mathrm{arrival}
$$

<figure markdown>
  ![Timing path](../assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">The four time quantities on a reg-to-reg path: Tclk2q, Tlogic, Tskew, Tsetup.</figcaption>
</figure>

**Where it bites**: WNS is the worst slack over all paths (Worst Negative Slack); TNS sums every negative slack. A WNS of zero with a very negative TNS means many mildly failing paths rather than one disaster.

### Corner (PVT)

**What it is**: a combination of process, voltage, and temperature. SS/0.99 V/125 °C is the slow corner; FF/1.1 V/−40 °C is the fast one. The same netlist can differ by 2–3× in delay across corners.

**Formula** (first-order intuition):

$$
t_{pd} \propto \frac{C_L \, V_{DD}}{(V_{DD} - V_{th})^{\alpha}}
$$

**Where it bites**: a single-corner timing report means nothing. Signoff needs at least the slowest corner for setup and the fastest for hold.

### OCV and CPPR

**What it is**: OCV (on-chip variation) admits that delays differ across one die, so data paths are made "late" and clock paths "early", deliberately adding pessimism. CPPR (common path pessimism removal) refunds the pessimism on the shared clock segment — one piece of clock wire cannot be both slow and fast.

**Formula** (required time with OCV and CPPR):

$$
\mathrm{required} = T_{period} + T_{skew}^{late} - T_{setup} + \mathrm{CPPR}
$$

**Where it bites**: CPPR is a refund on **real** common paths, not a general relaxation. Restructure the clock tree and the credit changes.

### Liberty timing library

**What it is**: the delay and power database for cells. Its core is a lookup table indexed by input transition and output load. NLDM is a voltage-source model; CCS/ECSM are current-source models — more accurate, much larger files.

**Formula** (table lookup plus interpolation):

$$
t_{cell} = \mathrm{LUT}\big(t_{in},\, C_{load}\big)
$$

**Where it bites**: every corner ships its own .lib. Load the wrong one and the entire timing report is void — check which corner `read_liberty` read before `report_checks`.

## Next

The next group all belongs to turning a netlist into geometry: floorplan, HPWL, legalization, tracks and congestion — [6.1.2 Physical implementation](02-physical.md).

---
title: Concepts, Formulas, and Diagrams
description: A reference manual of core EDA concepts — netlist, standard cell, AIG, Liberty, slack, CPPR, HPWL, DRC, LVS — each with a definition, a diagram, and one formula.
---

# Concepts, Formulas, and Diagrams

This is the lookup page of the handbook: every term that appears across the chapters, collected in one place, each entry written as **what it is → formula → diagram (optional) → where it bites**. It does not replace the chapters; it is what you open when reading a report, watching a log, or arguing with a colleague about a definition.

Entries follow the flow: netlist and timing first, physical implementation in the middle, verification and signoff at the end. Every example still uses the same four lines of RTL: `y = (a & b) | (~c & d)`, `q <= y`.

## 1. Design and netlist

### RTL (register transfer level)

**What it is**: a way of describing a circuit as registers plus combinational logic between them, updated only on a clock edge. RTL describes **behaviour**, not structure, which is why the same RTL can become an area-optimized or a speed-optimized netlist.

**Formula** (the synchronous update):

$$
q_{n+1} = f\big(q_n,\; x_n\big), \qquad \text{applied only when } \mathrm{clk} \uparrow
$$

**Where it bites**: what you can write is not what you can synthesize. `#10` delays, `initial`, `$display`, and `while` loops belong to simulation semantics.

### Netlist

**What it is**: the wiring list of a circuit — which cell instances exist, and which pin of each instance connects to which net. RTL is human intent; the netlist is the concrete circuit a tool produced.

**Formula** (three counts that synthesis, extraction, and LVS all care about):

$$
\text{cells} = |\{\text{instance}\}|, \quad
\text{nets} = |\{\text{net}\}|, \quad
\text{pins} = \sum_{c} |\text{pins}(c)|
$$

<figure markdown>
  ![RTL to netlist](assets/figures/fig-rtl-to-netlist.svg)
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
  ![AIG to NAND](assets/figures/fig-aig-mapping.svg)
  <figcaption markdown="1">The library has no OR gate, but a NAND-NAND structure implements OR, and the mapper exploits exactly that.</figcaption>
</figure>

**Where it bites**: mapping targets either minimum area or minimum delay, never both. Change one script flag and the netlist structure changes completely.

### Logic equivalence checking (LEC)

**What it is**: a mathematical proof that two circuits behave identically, instead of trusting simulation vectors. Build a miter: tie the same inputs together, XOR the corresponding outputs, and ask a SAT solver whether any input makes an XOR fire.

**Formula**:

$$
\mathrm{UNSAT}\Big(\text{miter}(C_{rtl},\, C_{net})\Big)
\;\Longleftrightarrow\;
C_{rtl} \equiv C_{net}
$$

**Where it bites**: equivalence depends on **initial-state assumptions**. If the reset sequence is not modelled, LEC may report "not equivalent" while the real problem is inconsistent assumptions.

## 2. Timing

### Clock, flip-flop, setup and hold

**What it is**: a flip-flop samples its input on the active clock edge. Two deadlines surround that edge: data must be stable some time **before** it (setup), and stay stable some time **after** it (hold).

<figure markdown>
  ![setup and hold](assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">The red window is setup, the blue one is hold; data changing inside a window is a violation.</figcaption>
</figure>

**Formula** (single-cycle constraint):

$$
T_{clk} \;\ge\; T_{clk2q} + T_{logic} + T_{setup} - T_{skew}
$$

**Where it bites**: setup violations are worst at the slow corner (SS) and can be fixed by lowering the clock; hold violations are worst at the fast corner (FF) and cannot — they need added delay or rerouting.

### arrival, required, slack

**What it is**: when a signal actually arrives (arrival), the latest moment it is allowed to arrive (required), and the difference (slack). Slack ≥ 0 means the path passes.

**Formula**:

$$
\mathrm{slack} = \mathrm{required} - \mathrm{arrival}
$$

<figure markdown>
  ![Timing path](assets/figures/fig-sta-path.svg)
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

## 3. Physical implementation

### Floorplan and utilization

**What it is**: fixing the die (chip boundary) and the core (area available for cells), placing IO pins and large macros (SRAM, PLL), and building the first version of the power grid. Utilization is total cell area over core area.

**Formula**:

$$
\mathrm{utilization} = \frac{\sum A_{cell}}{A_{core}}
$$

**Where it bites**: high utilization is not a virtue. Above roughly 85% routing usually fails because wires need room to pass.

### HPWL (half-perimeter wirelength)

**What it is**: the standard wirelength estimate — box all pins of a net and take half the perimeter. It needs no real routing, which is why placement uses it as its objective.

**Formula**:

$$
\mathrm{HPWL}(e) = \big(\max_i x_i - \min_i x_i\big) + \big(\max_i y_i - \min_i y_i\big)
$$

<figure markdown>
  ![HPWL bounding box](assets/figures/fig-hpwl.svg)
  <figcaption markdown="1">Five cells boxed by their net; width plus height is that net's HPWL.</figcaption>
</figure>

**Where it bites**: HPWL is good for small nets, optimistic for large ones, and blind to congestion — which is why placement adds density and congestion penalties.

### Legalization

**What it is**: analytical placement produces continuous coordinates that may overlap and may not lie on rows. Legalization snaps cells to the nearest legal position (site-aligned, inside a row, no overlap) while moving them as little as possible.

**Formula** (minimum displacement):

$$
\min \sum_i \big\| p_i - p_i^{legal} \big\|_1
\quad \text{s.t. no overlap, site-aligned}
$$

**Where it bites**: legalization always worsens HPWL. If placement ignored density, legalization will overcrowd a local region.

### Track, via, layer stack

**What it is**: routing resources form a layered grid. Each layer has a fixed pitch and legal center lines called tracks; layers connect through vias; adjacent layers usually alternate direction to limit crosstalk.

**Formula** (tracks available on one layer):

$$
N_{track} = \left\lfloor \frac{W_{core}}{\mathrm{pitch}} \right\rfloor
$$

**Where it bites**: pin density causes more routing failures than cell density — the number of pins a cell demands is bounded by local track count.

### Congestion

**What it is**: places where demand (nets that want to cross) exceeds supply (available tracks). Global routing measures overflow per gcell; detailed routing is where it actually hurts.

**Formula**:

$$
\mathrm{overflow} = \max\big(0,\; \mathrm{demand} - \mathrm{capacity}\big)
$$

<figure markdown>
  ![Routing flow](assets/figures/fig-routing.svg)
  <figcaption markdown="1">Global routing decides roughly where a net goes; detailed routing commits to tracks and vias.</figcaption>
</figure>

**Where it bites**: local congestion is usually a placement problem. Go back and add density penalty instead of grinding inside the router.

### CTS, skew, and latency

**What it is**: the clock must reach every flip-flop, ideally at the same moment. CTS inserts buffers to build a clock tree; skew is the spread between earliest and latest arrival, latency is the total delay from source to leaf.

**Formula**:

$$
\mathrm{skew} = \max_i t_i - \min_i t_i, \qquad
\mathrm{latency} = \max_i t_i
$$

(Some tools report latency as the average source-to-leaf delay; check which convention a report uses.)

<figure markdown>
  ![Clock tree](assets/figures/fig-clock-tree.svg)
  <figcaption markdown="1">Three buffer levels fan the clock to three leaves; unequal depth produces skew by construction.</figcaption>
</figure>

**Where it bites**: after CTS every timing number must be recomputed, because the clock is no longer ideal. Pre-CTS slack is a reference, not a verdict.

### PDN and IR drop

**What it is**: the power delivery network is a grid of metal stripes and vias. Current through metal and via resistance drops voltage, so cells see less than nominal VDD and run slower.

**Formula**:

$$
V_{cell} = V_{DD} - I \cdot R_{pdn}, \qquad
P_{dyn} = \alpha \, C \, V_{DD}^2 \, f
$$

**Where it bites**: IR drop is **local**. An acceptable average says nothing about individual cells; hotspots cluster near macros and in the die center.

### Antenna effect

**What it is**: during plasma etch, long metal lines collect charge. If the line connects only to a gate, there is no discharge path and the gate oxide can be damaged. The check compares metal area to gate area.

**Formula**:

$$
\mathrm{antenna\ ratio} = \frac{A_{metal}}{A_{gate}} \le \mathrm{limit}
$$

**Where it bites**: two fixes exist — jump the long wire to a higher layer (breaking the accumulation), or insert a reverse diode. Layer jumps add vias and can create new DRC violations.

## 4. Verification and signoff

### DRC (design rule check)

**What it is**: checking the layout against the foundry's geometric rules — minimum width, minimum spacing, enclosure, density, via rules. A clean DRC is a hard gate to tapeout.

**Formula** (the shape of a spacing rule):

$$
\mathrm{space}(A,B) \ge \max\big(s_{min},\; f(\text{width},\text{layer})\big)
$$

<figure markdown>
  ![Signoff checks](assets/figures/fig-signoff.svg)
  <figcaption markdown="1">Signoff is a set of six independent checks; failing any one sends you back to place and route.</figcaption>
</figure>

**Where it bites**: DRC decks contain thousands of rules and grow explosively with node. "I ran KLayout locally" is not "the foundry accepts it" — deck versions differ.

### LVS (layout versus schematic)

**What it is**: extract transistors and connectivity from the layout, compare against the source netlist, and require the two to be **isomorphic**: one-to-one node mapping, matching device types, preserved connections. A mismatch means the layout shorts, opens, or mis-wires something.

**Formula** (graph isomorphism, formalized):

$$
\exists\, \phi: V_{lay} \to V_{sch} \ \text{bijective}, \quad
(u,v) \in E_{lay} \iff (\phi(u),\phi(v)) \in E_{sch}
$$

**Where it bites**: passing LVS does not mean the design works — it only proves the layout matches the netlist you gave it. A wrong netlist passes happily.

### RCX and SPEF

**What it is**: parasitic extraction computes resistance and capacitance from layout geometry and writes SPEF, which is annotated back into STA. This is the main reason signoff timing differs from in-flow PnR timing.

**Formula** (Elmore delay of a distributed RC line):

$$
t_{Elmore} = \sum_i R_i \sum_{j \ge i} C_j
$$

**Where it bites**: extraction accuracy depends on layer and technology files. A wrong tech LEF or corner makes the SPEF wrong, and every timing conclusion after it worthless.

### Two halves of power

**What it is**: dynamic power comes from charging and discharging (plus short-circuit current); static power comes from leakage. The first grows with frequency; the second dominates as nodes shrink.

**Formula**:

$$
P_{total} = \underbrace{\alpha C V_{DD}^2 f}_{\text{dynamic}} + \underbrace{I_{leak} V_{DD}}_{\text{static}}
$$

**Where it bites**: lowering frequency only reduces dynamic power. Leakage needs power gating and multi-threshold cells (HVT/LVT mixed).

## 5. File formats at a glance

| Suffix | What it is | Written by | Read by |
| --- | --- | --- | --- |
| `.v` / `.sv` | RTL or gate-level netlist | humans / synthesis | simulators, synthesis, PnR |
| `.sdc` | timing constraints (clock, IO delay) | humans / scripts | synthesis, STA, PnR |
| `.lib` | Liberty delay and power library | foundry | synthesis, STA, PnR |
| `.lef` | cell physical abstracts and layer rules | foundry | PnR |
| `.def` | physical database after place and route | PnR | PnR, STA, layout tools |
| `.spef` | parasitic RC | extraction | STA |
| `.gds` / `.oas` | layout geometry | PnR / layout editor | DRC, LVS, foundry |
| `.json` | Yosys netlist (FPGA flow) | Yosys | nextpnr |
| `.pcf` / `.lpf` | FPGA pin constraints | humans | nextpnr |

<figure markdown>
  ![Formats and tools](assets/figures/fig-formats.svg)
  <figcaption markdown="1">Formats are the interfaces between stages: one stage's output file is the next stage's input.</figcaption>
</figure>

## 6. Units and abbreviations

| Abbreviation | Expansion | One-liner |
| --- | --- | --- |
| WNS | Worst Negative Slack | worst negative slack; the usual convergence metric |
| TNS | Total Negative Slack | sum of all negative slacks; shows how widespread failures are |
| DRV | Design Rule Violation | timing-side violations: transition, capacitance, fanout |
| CTS | Clock Tree Synthesis | building the clock distribution network |
| PnR | Place and Route | physical implementation |
| PDK | Process Design Kit | the foundry's design kit |
| LUT | Look-Up Table | the FPGA element that implements combinational logic |
| ECO | Engineering Change Order | a local patch without redoing the flow |
| NRE | Non-Recurring Engineering | one-time engineering cost |

To read in flow order, go back to [1.2 The whole flow at a glance](intro/02-flow-overview.md); to get your hands dirty, go to [5.1 Setting up the environment](labs/15-setup.md).

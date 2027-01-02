---
title: "Concepts: verification, formats, and units"
description: "The verification and signoff entries (DRC, LVS, RCX and SPEF, the two halves of power), plus a quick reference for file formats and a table of abbreviations."
---

# Concepts: verification, formats, and units

This group answers "is this layout the right circuit, and can it be built", and ends with a quick reference for file formats and abbreviations you can check while reading a report.

## Verification and signoff

### DRC (design rule check)

**What it is**: checking the layout against the foundry's geometric rules — minimum width, minimum spacing, enclosure, density, via rules. A clean DRC is a hard gate to tapeout (handing the layout to the foundry for fabrication).

**Formula** (the shape of a spacing rule):

$$
\mathrm{space}(A,B) \ge \max\big(s_{min},\; f(\text{width},\text{layer})\big)
$$

<figure markdown>
  ![Signoff checks](../assets/figures/fig-signoff.svg)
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

**What it is**: RCX (RC extraction, parasitic extraction) computes resistance and capacitance from layout geometry and writes SPEF (standard parasitic exchange format), which is annotated back into STA (static timing analysis). This is the main reason signoff timing differs from in-flow PnR (place and route) timing.

**Formula** (Elmore delay of a distributed RC line):

$$
t_{Elmore} = \sum_i R_i \sum_{j \ge i} C_j
$$

**Where it bites**: extraction accuracy depends on layer and technology files. A wrong tech LEF (library exchange format, the layer and via rules) or corner makes the SPEF wrong, and every timing conclusion after it worthless.

### Two halves of power

**What it is**: dynamic power comes from charging and discharging (plus short-circuit current); static power comes from leakage. The first grows with frequency; the second dominates as nodes shrink.

**Formula**:

$$
P_{total} = \underbrace{\alpha C V_{DD}^2 f}_{\text{dynamic}} + \underbrace{I_{leak} V_{DD}}_{\text{static}}
$$

**Where it bites**: lowering frequency only reduces dynamic power. Leakage needs power gating and multi-threshold cells (HVT/LVT mixed).

## File formats at a glance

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
  ![Formats and tools](../assets/figures/fig-formats.svg)
  <figcaption markdown="1">Formats are the interfaces between stages: one stage's output file is the next stage's input.</figcaption>
</figure>

## Units and abbreviations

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

## Next

The concept manual ends here. To run these checks yourself, go to [5.2 Lab 1 — Four Lines of RTL to GDS](../labs/16-lab-rtl2gds.md); to see how they are ordered in a real project and when the electrical side counts as green, revisit [3.5 Signoff and Handoff](../backend/signoff/01-two-stages.md). Sources for the tools and figures are in [Acknowledgements](../acknowledgements.md).


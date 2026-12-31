---
title: Signoff and Handoff
description: Signoff is not one step but a full set of pre-tapeout admission checks: Signoff Prep (RCX, MCMM STA, SI, power, IR drop, EM) and Physical Signoff (GDS, XOR, antenna, DRC, LVS, ERC/PERC, LEC, DFM), plus the package a fab actually receives.
---

# Signoff and Handoff

When routing ends the tool says "0 violations", but that claim is worth only so much: it used its own simplified models and only the rules it cares about. Signoff is a separate, independent pass that repeats the same checks with more accurate models.

More precisely, signoff is not one action but a whole set of admission checks before tapeout, in two stages: **Signoff Prep (electrical)**, run after detailed routing and metal fill, answers "does this circuit still hold with real parasitics at real process corners"; **Physical Signoff**, run on the exported GDSII, answers "can this layout be manufactured". Only when both stages are green may the final GDSII be exported and sent to the fab.

Anything red has exactly one decent exit: an ECO (engineering change order) — go back into the design, change it, re-extract, re-run. That is why signoff almost never passes on the first try.

## How the two stages divide the work

<figure markdown>
  ![The two-stage signoff flow](../assets/figures/signoff/signoff-01-two-stage-flow.webp)
  <figcaption markdown="1">The upper half is the electrical side: RCX → signoff STA (MCMM) → SI → power → IR drop → EM, and any red item drops back into ECO, then re-extraction and a fresh STA run. The lower half is the physical side: GDSII stream-out → XOR → antenna → DRC → LVS → ERC/PERC → LEC → DFM/yield, ending in the manual tapeout checklist. The two stages are serial: electrical must be fully green before physical starts.</figcaption>
</figure>

| Stage | When it runs | Inputs | The question it answers | What a red item costs |
| --- | --- | --- | --- | --- |
| Signoff Prep (electrical) | after detailed routing and metal fill | SPEF + Liberty + SDC + gate-level netlist | do timing, power, and supply hold under real models | change the netlist or the routing, then re-extract and re-run STA |
| Physical Signoff (physical) | after GDSII export | GDSII + the fab's full rule deck | can these shapes and connections be built | change the layout (fill, diodes, spacing, stubs), re-run DRC/LVS, re-export |

## Why in-flow "0 violations" does not count

In-flow checks are estimates made along the way: a router has to be fast, so it uses simplified RC, sampled rules, and single-corner timing. Signoff tools do not chase speed, they chase accuracy — full-deck DRC, transistor-level LVS, multi-corner STA, solver-grade parasitic extraction.

<figure markdown>
  ![The skeleton of signoff](../assets/figures/fig-signoff.svg)
  <figcaption markdown="1">This figure draws only the minimal set: DRC, LVS, STA, RCX back-annotation, IR drop, and antenna, each answering one "can this ship" question, with exactly two exits — an ECO loop, or a tapeout package. A real signoff adds XOR, ERC/PERC, LEC, and DFM on top; see the fifteen numbered items below.</figcaption>
</figure>

The difference is not "a bit more accuracy" but multiplicative: how many reports one signoff runs is corners times checks times modes.

$$\text{#reports}\approx \#\text{corners}\times\#\text{checks}\times\#\text{modes}$$

A corner is a process/voltage/temperature combination; a mode is a functional mode (normal, test, low power). A dozen timing reports on a mid-size project is normal, which is exactly why signoff needs a scripted flow and a strict report naming scheme.

<figure markdown>
  ![The five questions signoff must answer](../assets/figures/signoff/signoff-05-five-questions.webp)
  <figcaption markdown="1">Signoff is not running a few reports; it is standing behind five kinds of metric at the same time.</figcaption>
</figure>

- Five questions: timing (slack per corner), power and IR drop, physical verification (DRC/LVS clean), parasitics (RC matching silicon), DFM and yield.
- Three preconditions: one set of data (same netlist, parasitics and constraints), complete corners, and reproducibility from scripts.
- Signoff is not the end: any failing metric sends you back to implementation for another round.

## Freezing the geometry: fill and decap first

The first job of signoff is not to run checks but to make the layout final:

1. **Fill cell / decap insertion**: empty areas are tiled with fill cells and decoupling capacitance so the well and the power rails form continuous paths everywhere and CMP metal density is uniform across the die. Once this is done the geometry is frozen — any later functional change drags every earlier step along with it.
2. **Metal fill changes capacitance**: the fill shapes couple to signal wires, so parasitics shift after fill; extraction therefore has to come after it.

Getting this order wrong (extract first, fill later) is the most common systematic mistake in beginner flows: the reports will look wonderful, but they describe a different layout.

<figure markdown>
  ![Fill and decap: metal dummy and decoupling capacitors in the empty area](../assets/figures/signoff/signoff-09-fill-decap.webp)
  <figcaption markdown="1">Filling is not "covering the blank area" — it satisfies two process constraints at once: metal density and supply stability.</figcaption>
</figure>

- Metal fill connects to nothing; it only pushes each layer's metal density into the CMP window. Too little density means uneven polishing, drifting metal thickness and drifting resistance.
- Fill cells and decaps sit on empty cell sites: a decap holds local charge and damps supply ripple and dynamic IR drop.
- Insertion happens after detailed routing and before GDSII export; reverse the order (extract first, fill later) and every report describes a different layout.
- Fill changes parasitics and density, so re-run RCX → STA → DRC afterwards.

## Signoff Prep: the electrical side

Signoff does not accept in-memory objects, only files. If any of the four inputs is missing or version-mismatched the report is worthless — pairing a `tt` `.lib` with an `ss` SPEF yields slack with no meaning.

- Layout: `write_gds` or `def2gds` expands the DEF's cell coordinates and wires into a full GDS;
- Netlist: the post-route gate-level netlist (it may carry delays, but LVS needs only topology and device parameters);
- Parasitics: the SPEF produced by RCX;
- Constraints and libraries: the SDC and the `.lib` of the matching corner.

### 1 Parasitic extraction: RCX / PEX

Derive each net's R and C from layout geometry and write the standard SPEF format. Tools are StarRC, Quantus, Calibre xACT, OpenRCX and the like, producing one file per RC corner — Cworst, Cbest, RCworst, RCbest, Typical — for STA to back-annotate corner by corner. Extraction is the first link of the whole electrical chain: if it is wrong, everything after it is wrong. See [3.6 Parasitic Extraction (PEX)](17-pex.md) for the mechanism and the accuracy tiers.
```text
layout (GDS/DEF) ──RCX/PEX──▶ SPEF ──read_spef──▶ STA ──▶ slack

```

**Why signoff STA and in-flow STA disagree** has three causes, all of which matter:

1. **Extraction accuracy**: in-flow numbers often come from area/perimeter formulas, signoff uses field solvers or finer RC tables;
2. **Corner coverage**: signoff runs every process/voltage/temperature combination, in-flow runs one or two;
3. **OCV settings**: signoff derates and AOCV/POCV tables are more conservative, or at least finer — the two sets of numbers are not directly comparable.

So "+0.05 ns slack in flow" does not mean signoff passes; you budget margin for it.

### 2 Signoff STA (MCMM)

The difference between signoff STA and in-flow STA is not which command you type but coverage: MCMM (multi-corner multi-mode) demands one timing view per corner and per mode, and setup/hold clean in all of them at once.

| Check | Worst corner | Why |
| --- | --- | --- |
| setup | slow corner SS, low voltage, high temperature | cells and wires slow down, the data path grows, the period does not |
| hold | fast corner FF, high voltage, low temperature | data arrives too early and is still moving after the clock edge |

Two families of criteria: timing looks at WNS / TNS (both must be zero), electrical rules look at the three DRV classes — max transition, max capacitance, max fanout. How on-chip variation derates get applied, and how much, is covered in [3.7 OCV - On-Chip Variation](18-ocv.md).

### 3 Signal integrity: SI

Feed the SPEF with **coupling capacitance** plus switching activity, and compute two things: delta delay from coupling noise (a neighbour switching makes this wire's delay stretch or shrink), and glitches (spurs that a downstream flip-flop may capture by mistake). The criterion is not "zero" but "the crosstalk increment fits inside the reserved margin, and no glitch is lethal" — which is why the timing budget sets a slice aside for SI up front.

### 4 Power

Tools are PrimePower, Joules and the like; inputs are the netlist plus VCD/SAIF activity; outputs report three terms separately: internal (short-circuit and charging), switching (wire capacitance), and leakage (static). Each is compared against its budget; if any is over, the package and cooling selection no longer holds.

### 5 Static and dynamic IR drop

The metal grid has resistance, so current flow drops voltage. A cell sees less than nominal $V_{DD}$, slows down, and in the worst case a flip-flop simply fails. The metric is how many percent the worst node loses:

| Type | Stimulus | Typical criterion |
| --- | --- | --- |
| static IR drop | average current | drop < 5% of $V_{DD}$ |
| dynamic IR drop | transient waveform in the worst switching window | instantaneous drop < 10% of $V_{DD}$ |

### 6 Electromigration: EM

**EM** and IR drop are usually lumped together as "power integrity", but the failure mechanisms differ: at high current density, metal atoms are pushed along by the electron flow; over time voids and hillocks form, and the wire opens or shorts. Both reduce to one current-density test:

$$J=\frac{I}{W\cdot T}\le J_{\max}(T,\text{duty})$$

$W$ is wire width, $T$ is metal thickness, and $J_{\max}$ falls as temperature and duty cycle rise. So a wider power grid is not "safe without arithmetic" — raise the temperature and the allowed density drops, which is why signoff checks at the worst temperature. The criterion is a ten-year lifetime limit, evaluated separately for metal lines and for vias.

### ECO: the only exit for a red item

A red item is never "note it and move on"; you go back into the design: insert buffers, add power straps, add decap, widen metal. Then re-extract parasitics and re-run STA, power, IR, and EM until everything is green.

<figure markdown>
  ![Inserting a buffer to isolate load](../assets/figures/signoff/signoff-02-buffer-eco.webp)
  <figcaption markdown="1">The most common ECO move is inserting a buffer: the driver now sees a single input, the heavy load hides behind the buffer, the edge steepens, and the arrival time comes earlier. The price is area, power, and the fact that the new buffer itself enters the delay of the clock and data paths.</figcaption>
</figure>

!!! warning "Re-extract after every ECO"
    An ECO changes metal, so the geometry changes and the previous SPEF is stale. Reporting "fixed" right after the edit is navigating with an old map — re-extract, re-run STA, and only then export.

<figure markdown>
  ![Power and IR drop bite back at timing](../assets/figures/signoff/signoff-06-ir-drop.webp)
  <figcaption markdown="1">IR drop bites back at timing: lower voltage → slower cells → setup violations → fixing timing adds switching and power.</figcaption>
</figure>

- Static drop follows average current and reflects the grid's own resistance; dynamic drop follows peak current at clock edges and simultaneous switching.
- Watch three things: power-grid resistance and via count, package and board supply drop, and the interplay of temperature and leakage.
- So IR drop and timing are mutually causal and must close together, never one after the other.

<figure markdown>
  ![The ECO loop: locate, change the netlist or routing, re-extract](../assets/figures/signoff/signoff-12-eco-loop.webp)
  <figcaption markdown="1">One ECO round is a closed loop: locate the violation → change netlist or routing → re-extract RC → re-run STA, and loop while it is still red.</figcaption>
</figure>

- When: timing violations (swap drive strength, insert a buffer, resize), DRC and antenna red items (local re-route, jumper), LVS mismatch (add a connection, delete an extra device).
- Two kinds: a functional ECO changes logic and must pass LEC; a physical ECO only moves layout and routing, leaving logic untouched.
- Cost: re-work gets more expensive the later it lands — one ECO means re-extraction and a full signoff re-run.
- Rule of thumb: keep the change inside the intended region, then use XOR to confirm nothing else moved.

## Physical Signoff: the physical side

### 7 GDSII stream-out

Write the final layout as GDSII (or OASIS). This file is the single physical source of truth; every later check runs against it. A safe practice is to stream out with two independent tools (Magic and KLayout, for example) and diff the two outputs — writer bugs are harder to notice than checker bugs.

### 8 XOR

XOR the current GDS against the previous revision; the differences should be only the fill and ECO edits you intended. XOR is cheap self-defence: it catches shapes lost during export, wires a tool quietly deleted, and cells modified by accident.

<figure markdown>
  ![XOR: layer-by-layer boolean XOR of two GDS versions](../assets/figures/signoff/signoff-10-xor.webp)
  <figcaption markdown="1">XOR the two layouts layer by layer and read the difference geometry — it checks the picture, not a report headline.</figcaption>
</figure>

- What to compare: exported GDSII against the router GDSII (fill and tap insertion did not touch the circuit), a restarted run against the previous one (the tool is reproducible), and before against after an ECO (the change stayed where intended).
- The criterion: differences may appear only on whitelisted layers (fill, tapcell, welltap); a difference on signal wires, power rings or cell placement is a red item.
- Cost of failure: an unconfirmed difference may mean the circuit was quietly modified, and an all-green DRC / LVS is then untrustworthy too.

### 9 Antenna check

Long metal accumulates charge during plasma etch; with nowhere to go, that charge ruptures the gate oxide and leaves damage that never heals. The criterion is the antenna ratio (metal area to connected gate area) staying inside the rule; if it does not, insert an antenna diode to bleed the charge away, or jump to a higher metal layer to break the long run.

### 10 DRC

Run the fab's complete rule deck: minimum width, spacing, enclosure, density, double-patterning colouring, and so on. The criterion is **zero violations**; anything genuinely unfixable needs a waiver backed by the fab's written approval, not a local decision to ignore it.

### 11 LVS

LVS (layout versus schematic) is a **graph isomorphism** test. On one side sits the transistor-level netlist extracted from layout (devices, connections, parameters); on the other sits the source netlist used for synthesis and layout. The tool decides whether these are the same graph with different node numbering.

Formally, there exists a bijection $f$ from layout nodes to schematic nodes that preserves edges:

$$\exists\, f:\;V_{L}\to V_{S}\ \text{bijective},\quad
(u,v)\in E_{L}\iff\bigl(f(u),f(v)\bigr)\in E_{S}$$

Device parameters must also agree within tolerance (width/length ratios, parallel multiplicity). Real tools group devices by type, prune by connectivity degree, then run subgraph matching; a "mismatch" in the report usually means a node with no counterpart, or an extra/missing edge. The usual violations are opens (something unconnected that should connect), shorts (something connected that should not be), device mismatch (wrong type or size), and port swaps (a reversed pin order).

!!! note "Why LVS reports so many false errors"
    Power and ground nets, dummy devices, and substrate contacts are represented differently on the two sides, and the tool needs a setup file to be told "ignore these". That is why the LVS setup (the `netgen` `.tcl`) belongs to the signoff flow just like the DRC deck, and should never be edited casually.

### 12 ERC / PERC

Electrical and reliability rules: floating gates, complete ESD paths, latch-up guard rings and substrate contacts in place, antenna rules holding across the full chain. None of them change function, but they decide whether the chip survives power-up and whether it still works after a few years.

<figure markdown>
  ![ERC and PERC: is the connection sane](../assets/figures/signoff/signoff-11-erc-perc.webp)
  <figcaption markdown="1">DRC governs geometry, ERC governs whether the connection makes sense, PERC carries project-specific placement rules — none of the three is optional.</figcaption>
</figure>

- ERC looks at floating inputs, shorted outputs, drive conflicts, substrate and supply paths, unconnected pins and floating nodes.
- PERC (programmable electrical rule check) lets a project write its own rules, such as "these cells may not be adjacent" or "this net may not cross that region".
- Cost of failure: a floating input leaks and sits at an undefined level; a drive conflict draws short-circuit current and can burn silicon.

### 13 Logic equivalence check: LEC

After ECOs, re-synthesis, and clock tree optimisation the netlist no longer corresponds line by line to the original RTL. LEC (Conformal, Formality, EQY) uses formal methods to prove the old and new netlists are point-by-point equivalent in logic, which is how an ECO is prevented from smuggling in an unnoticed functional change.

### 14 DFM / yield

The last manufacturability layer: is metal density uniform, will CMP leave dishing, are critical vias redundant, are the recommended rules satisfied as far as possible. It produces no violation list; it only moves yield.

### 15 The check matrix: inputs, criteria, consequences

<figure markdown>
  ![The signoff check matrix](../assets/figures/signoff/signoff-03-check-matrix.webp)
  <figcaption markdown="1">Every check's input, typical criterion, and cost of failure pressed into one quick-reference table. Any red row goes back to ECO, then re-extraction and a fresh STA run; only an all-green matrix may export the final GDSII. The bottom line states why the FPGA flow has no such chain.</figcaption>
</figure>

<figure markdown>
  ![LVS: extracting a layout netlist and comparing it with the schematic](../assets/figures/signoff/signoff-04-lvs.webp)
  <figcaption markdown="1">LVS compares connectivity, not geometry: how the layout is drawn does not matter, the circuit it connects must match the schematic.</figcaption>
</figure>

- Extract devices and wires from the layout first (poly, diffusion, contact, metal and the layer relationships) to obtain a layout netlist.
- Then compare it with the schematic netlist by isomorphism: device type, size and topological connection must correspond one to one.
- There are only two outcomes: MATCH, or MISMATCH (short, open, missing device, wrong size) — and every mismatch goes back to the layout.

## Checks and typical tools

| Check | Typical tools | Cost of failing |
| --- | --- | --- |
| parasitic extraction RCX/PEX | StarRC, Quantus, Calibre xACT, OpenRCX | every later electrical conclusion loses its basis |
| signoff STA | PrimeTime, OpenSTA | optimistic timing, the chip misses its target frequency |
| signal integrity SI | PrimeTime SI, Tempus | crosstalk margin eroded, random logic failures |
| power | PrimePower, Joules | package and cooling selection no longer holds |
| IR drop | RedHawk, Voltus | local voltage collapse, functional failure |
| EM | RedHawk, Voltus | metal lines or vias open over time |
| DRC | Calibre, KLayout | the fab rejects the data or yield collapses |
| LVS | Calibre, Netgen | the layout is not the circuit — scrap |
| ERC / PERC | Calibre PERC | damage at power-up, or a short service life |
| LEC | Conformal, Formality, EQY | an ECO smuggles in a functional change |
| DFM / yield | vendor DFM decks | yield loss |

<figure markdown>
  ![The three clean bills of physical verification](../assets/figures/signoff/signoff-07-physical-verify.webp)
  <figcaption markdown="1">DRC reads geometry, LVS reads the circuit, PEX hands parasitics back to timing; all three must clear before tapeout.</figcaption>
</figure>

- DRC: width, spacing, enclosure, density, antenna — otherwise the shapes cannot be printed faithfully.
- LVS: compare device types, sizes and connectivity; a failure means the layout is not the schematic circuit.
- PEX: emit the R and C netlist that timing and power analysis consume.

## The order, on one page
<figure markdown>
  ![The order of signoff](../assets/figures/fig-signoff-order.svg)
  <figcaption markdown="1">Four stages make a signoff: freeze the geometry, extract parasitics, check the electrical side, check the physical side, then review by hand — with the ECO loop catching red items in between.</figcaption>
</figure>

- The extraction chain: routing done → fill / decap (geometry frozen) → RCX / PEX producing SPEF → signoff STA (MCMM) → SI → power → IR drop → EM.
- Any red item goes to ECO (buffer / strap / decap / widen); once changed, extraction is re-run and SPEF is regenerated.
- Only when the electrical side is all green does the physical side start: GDSII stream-out → XOR → antenna → DRC → LVS → ERC / PERC → LEC → DFM / yield.
- The last gate is the manual Tapeout checklist; pass it and the design ships.

Two places in that order must not be swapped: fill before extraction, and LEC after DRC and LVS (LEC works on netlists, not layout, but the netlist it must prove is the final one).

## Tapeout checklist (manual review)

Even with every tool green there is a pass that only a human can do, because tools answer "did the rules pass", not "is the handoff correct":

- **Versions aligned**: RTL / netlist / Liberty / LEF / rule deck / EDA tool versions, all recorded in the handoff log — miss one and nobody can say which inputs produced this GDS;
- **RC tech file and SPEF**: the tech file matches the process, the SPEF covers every corner, contains no shorts, and back-annotates without warnings;
- **STA log**: no unconstrained paths, no unexplained silence, SPEF back-annotation confirmed (the log shows how many nets were read);
- **IR / EM logs**: no power domain skipped, toggle rates match the spec (a wrong activity number corrupts both the power and the IR conclusions);
- **DRC waivers**: each one carries written fab approval and maps one-to-one onto the waiver file;
- **LVS soft check**: results match expectations (a soft check lets some "known acceptable" differences through — write down why);
- **Vendor checklists for special IP**: SRAM, PLL, IO, and analog blocks each have their own delivery requirements; go through them item by item.

<figure markdown>
  ![DFM and yield](../assets/figures/signoff/signoff-08-dfm-yield.webp)
  <figcaption markdown="1">DFM is a probability problem, not a rule problem: a clean DRC means no rule is broken, not that every die works.</figcaption>
</figure>

- Four yield killers: antenna effects, low metal density (uneven CMP), narrow notches and lines (lithography breaks), dense via arrays (resistance and reliability).
- Three remedies: diodes or layer jumps to bleed charge, dummy metal to restore density, wider critical lines and redundant vias.
- Yield falls with defect density and die area — the bigger the die, the lower the yield.

<figure markdown>
  ![Tapeout checklist: manual review after everything is green](../assets/figures/signoff/signoff-13-tapeout-checklist.webp)
  <figcaption markdown="1">Tools only check the rules they know; package, versions, recipients and boundary conditions need a human.</figcaption>
</figure>

- The list: GDSII version and checksum, DRC/LVS cleared and archived, positive slack in every corner, IR drop and EM within budget, antenna and XOR confirmed item by item, supply pads matching package pins, metal density and fill coverage met, LEC passed, plus written sign-off from the fab-facing parties.
- What to focus on: data consistency (one netlist, one set of parasitics, one set of constraints), corner completeness (process, voltage, temperature and mode), reproducibility (scripted, traceable).
- The handoff package: final GDSII, netlist, constraints, timing and physical verification reports, layout notes.

## The handoff package

Once signoff passes, the data is packaged for the fab or the downstream team. A complete handoff usually contains:

| Artifact | Content | Note |
| --- | --- | --- |
| GDSII / OASIS | full layout | the single physical source of truth |
| gate-level netlist | `.v` | must correspond to the GDS for LVS re-checks |
| `.lib` / `.lef` | timing models and abstracts | for integration at the next level |
| SPEF | parasitics | so system-level STA can recompute |
| SDC | constraints | shipped with the timing reports |
| report set | DRC/LVS/STA/IR/EM/antenna | each with tool version and corner |
| README / version log | chip name, process, area, frequency, known issues | you will thank yourself in six months |

## Running the signoff
```bash
# 1. DRC: batch KLayout through the rule deck; expect "no errors" or a violation count of 0
#    The deck path changes with PDK versions, confirm it with ls first
klayout -b -r "$PDK_ROOT/sky130A/libs.tech/klayout/drc/sky130A.lydrc" \
        -rd input=layout.gds -rd report=drc.lyrdb

# 2. LVS: extracted layout netlist vs source netlist; expect "Circuits match uniquely"
#    Replace the two .spice files and the setup script with whatever your export produced
netgen -batch lvs "layout.spice and_or" "netlist.spice and_or" \
       "$PDK_ROOT/sky130A/libs.tech/netgen/sky130A_setup.tcl" lvs.rpt

# 3. Signoff STA: read the SPEF and report again; the script sets corners and OCV
sta signoff.tcl     # expect worst slack >= 0 and TNS = 0 at the end

# 4. Archive: keep every report next to the tool versions
openroad -version > reports/tool_versions.txt

```

In a real flow these three steps are chained by a script that reads parameters from a config file. They are spelled out here so you can substitute your own paths — and so you can see exactly which inputs signoff depends on.

## Re-work gets more expensive the later it is found

The same bug costs wildly different amounts depending on when it surfaces: a one-line script change at placement time and a few seconds of re-run; possibly hours of re-run at routing time; a mask change after tapeout, which turns "engineering hours" into "money plus months"; and a whole scrapped lot if the bug only shows up on returned silicon.

That is why signoff is deliberately independent of the PnR tool, and why "it should be fine" is not an argument.

!!! warning "Signoff is not a formality"
    Treating signoff as "press the last button" is the most common project mistake. Someone has to read the reports: was each violation fixed, or waived? Is the reason for every waiver in the version log? Those two answers decide whether a chip passed signoff or merely appeared to.

<figure markdown>
  ![Where back-end time actually goes](../assets/figures/flow/flow-03-time-share.webp)
  <figcaption markdown="1">Most back-end time goes to place-and-route and timing closure; signoff is a small slice yet the likeliest to force re-work.</figcaption>
</figure>

- Indicative split: place and route 35%, timing optimisation and closure 25%, physical verification (DRC/LVS) 18%, parasitic extraction and simulation 14%, power and integrity signoff 8%.
- The first two are about 60% — which is why fast runs and easy edits beat a bigger pile of signoff scripts (numbers vary by project and node, order of magnitude only).

## FPGA and nextpnr: this chain does not exist

Move those fifteen items onto an FPGA and most of them have nowhere to stand: the routing resources are fixed and pre-characterised at the factory, so there is no per-design geometry and therefore no PEX; there are no masks, so there is no DRC/LVS/GDSII; there is no custom power grid, so there is no IR or EM.

What "signoff" means for nextpnr shrinks to three things:

1. **Timing closure**: setup and hold clean at the frequency given to `--freq`, no negative slack anywhere in the report;
2. **Resources and congestion**: logic, registers, BRAM, and DSP do not overflow, no unrouted nets remain, and the congestion report has no surprises;
3. **Bitstream generation**: `icepack` (iCE40) or `ecppack` (ECP5) turns the routed result into a programmable bitstream — that step is the handoff.

That other path deserves its own walk-through; see [4.1 FPGA versus ASIC](../fpga/13-fpga-basics.md).

## Next

Two items on this list deserve their own pages: the step that turns geometry into an electrical model is [3.6 Parasitic Extraction (PEX)](17-pex.md), and where those STA derates come from is [3.7 OCV - On-Chip Variation](18-ocv.md).

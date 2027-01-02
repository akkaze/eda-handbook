---
title: Parasitic Extraction (PEX)
description: Extraction translates layout geometry into resistance and capacitance: why it has to follow detailed routing, how its accuracy appears in tiers through the flow, and where it sits in the signoff chain and where it stops.
---

# Parasitic Extraction (PEX)

Synthesis → placement → CTS → routing → **parasitic extraction** → signoff STA / power / SI / EM-IR.

Parasitic extraction (PEX, also written RCX) fills exactly that one slot: it translates layout geometry into a circuit. The input is geometry (DEF — the design exchange format holding post-route cell placements and wires — or GDSII, plus process files), the output is an electrical model (SPEF, or DSPF when a detailed node hierarchy is wanted; converted to SDF, the standard delay format, when a gate-level simulation needs it). It moves no shapes and optimises no path — **it only translates geometry, it does not optimise**.

RC decides four things at once, and the accuracy of the model decides how early you can see a problem and how late you dare to believe the answer.

<figure markdown>
  ![What interconnect RC affects and what model accuracy costs](../assets/figures/pex/pex-03-rc-impacts.webp)
  <figcaption markdown="1">RC decides timing, power, signal integrity, and reliability; accuracy tiers decide cost and trust.</figcaption>
</figure>

- **Timing**: delay scales with $R \times C$, and a long wire's RC grows with the square of its length; setup and hold both feel it.
- **Power**: dynamic power scales with $C \times V^2 \times f$; the $R$ on the supply wire causes IR drop (a voltage droop), which in turn stretches cell delay.
- **Signal integrity**: coupling capacitance $C_c$ between wires injects crosstalk noise onto the victim wire.
- **Reliability and area**: narrow wires are current-limited by electromigration (EM); widening wires and adding buffers to cut RC eats routing area.
- Accuracy is tiered: fast estimate (unit-length $R_p$ and $C_p$ times length) → lumped π/T model → distributed RC tree → full-wave SPICE, the more accurate the slower.

## Where it sits in the flow

<figure markdown>
  ![synthesis → placement → CTS → routing → PEX → signoff → power → SI → EM-IR, plus the loop after a geometry change](../assets/figures/fig-pex-flow.svg)
  <figcaption markdown="1">PEX sits immediately after routing and hands its SPEF to signoff STA, power, SI and EM-IR.</figcaption>
</figure>

- Anything that comes back red returns to ECO (DRC fixes, fill, macro moves); as soon as the geometry changes, last round's extraction is void and the loop restarts at PEX.
- On this ring PEX is the only node that both depends on geometry and is depended on by everything downstream.

Sitting after routing is not a convention but a physical necessity: before routing, layer, width, spacing, and neighbour relationships are all undecided, so there is nothing to translate. Conversely, after any event that changes the geometry, the SPEF computed last round is stale and must be redone — which is why an ECO night in a signoff flow tends to run till morning.

## Inputs and outputs

| Side | Contents |
| --- | --- |
| Input | Geometry: DEF (post-route, pre-GDS) or GDSII (including fill, the most complete); process: layer stack, permittivity, sheet resistance, look-up tables for area and fringe capacitance; libraries: in-cell RC or pin capacitance |
| Output | SPEF or DSPF: each net broken into RC segments (R nodes plus ground and coupling capacitance); converted to SDF only when gate-level simulation needs it |

One geometry usually yields one SPEF per RC corner (Cworst, Cbest, RCworst, RCbest, Typical); how signoff uses each corner is covered in [3.5 Signoff and Handoff](signoff/01-two-stages.md). The SPEF header states its units (pF, ohm, ns) and the design name — reading the units wrong is the classic "everything looks broken" failure: every delay off by a factor of a thousand, so check units before you check models.

## Accuracy tiers: PEX appears several times

The same action shows up repeatedly through the flow, at different accuracy. Signoff only accepts the last one.

One RC network, seven stages, seven algorithms: accuracy tightens step by step and runtime grows with it.

<figure markdown>
  ![Where RC matters and which algorithm each stage uses](../assets/figures/pex/pex-04-rc-stages.webp)
  <figcaption markdown="1">Seven stages, seven algorithms, from fanout-based estimates to a SPICE matrix solve.</figcaption>
</figure>

- Cheap on the left: synthesis uses wire load models (WLM — a statistical table mapping fanout to wirelength and capacitance), placement multiplies unit-length $R_p$, $C_p$ by wirelength.
- Expensive on the right: post-route segmented extraction, Elmore tree solving during timing optimization, SPEF back-annotation for signoff STA, and SPICE or matrix solving for signoff SI and IR.
- The compromise: critical paths and clock nets keep fine-grained RC, ordinary nets are reduced to a π or T model.

| Stage | Model used | What it is for |
| --- | --- | --- |
| before placement | wireload models or statistical estimates (wire length and capacitance from fanout) | early feasibility, timing budgets |
| after placement, before routing | virtual-route estimates | fast STA, is the direction right |
| after CTS | dedicated extraction of the clock network | skew (the arrival difference of one clock at different registers) and whole-tree delay |
| after detailed routing | full 3-D field solving (or layered tables corrected by a solver) | signoff STA, power, crosstalk, EM-IR |
| after metal fill | re-extraction | fill shapes change capacitance, so it must be recomputed |
| package / board | package RLC models | system-level SI |

The further along, the more accurate and the slower: the pre-placement pass is a millisecond formula, the post-route pass may take hours. The design principle of the toolchain is "cheap models make decisions early, expensive models pass judgement late".

## Why it must come after routing

Wire resistance follows directly from geometry:

$$R = \rho \frac{L}{W}$$

A wire's total capacitance has three parts: the parallel-plate capacitance to ground, the fringe capacitance, and the coupling capacitance to its neighbours.

$$C_{\text{total}} = C_{\text{area}} + C_{\text{fringe}} + \sum C_{\text{coupling}}$$

Path delay accumulates through the Elmore approximation — every resistor sees the sum of all capacitance downstream of it:

$$t_d \approx \sum_i R_i \cdot \sum_{j\ge i} C_j$$

In those three expressions, the layer, the width $W$, the length $L$, the spacing to neighbours, and the parallel run length beside them are all decided by routing. Change the layer and both $\rho$ and the capacitance per unit length change; widen the wire and $R$ falls while $C_{\text{area}}$ rises; move closer to a neighbour and $C_{\text{coupling}}$ rises. So the delay a router reports internally is only its own estimate; the real number must be extracted from the real geometry.

<figure markdown>
  ![The metal stack (left) and a cross-section of two wires on one layer (right), with the four dimensions W, T, S and H](../assets/figures/fig-metal-stack.svg)
  <figcaption markdown="1">Left: the metal stack — layers get thicker towards the top, ILD sits between them, the Si substrate at the bottom; changing layers means a different $\rho$ and a different capacitance per unit area.</figcaption>
</figure>

- Right: two wires on the same layer — resistance depends only on width $W$ and thickness $T$, capacitance to ground on the distance $H$ to the layers above and below, and coupling capacitance on the spacing $S$.
- Extraction is exactly this: plug the numbers measured off the layout into the expressions above.

### How Elmore computes it

"Each resistance sees every downstream capacitance" is the definition; to compute every node in $O(n)$ the tree is walked twice.

<figure markdown>
  ![The Elmore algorithm: principle and flow](../assets/figures/pex/pex-05-elmore.webp)
  <figcaption markdown="1">Two tree traversals: post-order for downstream capacitance, pre-order for delay.</figcaption>
</figure>

- Preconditions: no resistive loops, all capacitance to ground, a unique path from the source to every node — with a loop, "downstream" stops being well defined.
- Pass 1 (post-order, leaves → root): $C_{ik} = C_k + \sum_{c \in \text{children}(k)} C_{ic}$, giving every resistance its downstream capacitance.
- Pass 2 (pre-order, root → leaves): $T_k = T_{\text{parent}(k)} + R_k \cdot C_{1k}$, giving every node's delay in one sweep.
- Meaning: $T_i$ is the first moment of the impulse response, $\int_0^\infty t\,h_i(t)\,dt$ — the waveform's centre of mass. The 50% delay of a pure RC is $0.693RC$, and Elmore is an upper bound, i.e. conservative.
- Long-wire consequence: $T = \frac{1}{2}rCL^2$ grows with the square of length, so long wires need repeaters.

!!! note "Why coupling capacitance is listed separately"
    $C_{\text{coupling}}$ does not go to ground, it connects two wires: when the neighbour switches, charge is pushed back and forth on this wire and its delay stretches or shrinks. That is where crosstalk (SI) comes from, and why SI needs a SPEF **with** coupling capacitance rather than a ground-only simplification.

### From geometry to an RC circuit, in four steps

Extraction is not one calculation but four: cut segments, give each segment its R and C, assemble the RC tree, reduce it where possible.

<figure markdown>
  ![Interconnect extraction: how layout geometry becomes an RC circuit](../assets/figures/pex/pex-06-layout-to-rc.webp)
  <figcaption markdown="1">Cut segments → assign R and C → assemble a distributed RC tree → reduce to π where possible.</figcaption>
</figure>

- **Cut segments** at pins, vias, corners, and anywhere the neighbour relation changes — the field is discontinuous there, and only inside a segment is it roughly uniform.
- **Assign R and C**: $R = R_\square \cdot \frac{L}{W}$ (sheet resistance times length over width), $C_g = C_{\text{area}} \cdot W L + C_{\text{fringe}} \cdot L$, and coupling $C_c = c_{\text{couple}} \cdot L_{\text{overlap}}$.
- **Assemble the tree**: small series R per segment and small capacitance to ground give the physically faithful distributed RC ladder.
- **Reduce**: ordinary nets collapse to a π model (split $C/2$ at each end around $R$), critical nets keep the distributed form; Elmore then sums $R_j \cdot C_{\text{down},j}$ along the tree.

## How it splits with DRC and LVS

DRC, LVS and PEX read the same geometry — one GDSII, one layer definition, one set of process data — but they ask three different questions:

- **DRC** (design rule check): can these shapes be manufactured at all.
- **LVS** (layout versus schematic): is the circuit these shapes connect the one I asked for.
- **PEX**: electrically, how much R and C is that circuit.

The first two answer discretely: pass, or a violation list. The third answers continuously: a string of resistances and capacitances. That difference fixes the order: **extracting before DRC and LVS are clean means computing RC for a circuit that cannot be built, or is wired wrong** — and a precise number for the wrong circuit is worth nothing.

<figure markdown>
  ![Geometry passes DRC and then LVS as two gates before PEX; each check emits its own output downwards — a violation list, a difference report, a SPEF — and violations return to a layout fix while the SPEF goes to signoff](../assets/figures/fig-geometry-checks.svg)
  <figcaption markdown="1">One geometry, three checks in order.</figcaption>
</figure>

- DRC (design rule check) and LVS (layout vs schematic) answer with discrete violations — illegal shapes, mismatched connectivity — which go back to the layout and must be re-run afterwards.
- PEX (parasitic extraction) answers with a continuous SPEF that goes straight to signoff.

- The first two are gates, not parallel branches to be skipped: only once they are clean does the SPEF say anything worth discussing.

### DRC checks geometric legality

DRC is not one rule but a family of rule sets, tiered by PDK (process design kit, the process vendor's design kit). The four usual kinds have quite different criteria:

$$W \ge W_{\min}, \qquad S \ge S_{\min}, \qquad A \ge A_{\min}$$

$$D_{\min} \le \frac{A_{\text{metal}}(\text{window})}{A_{\text{window}}} \le D_{\max}$$

$$AR = \frac{A_{\text{metal}}}{A_{\text{gate}}} \le AR_{\max}$$

The first is the dimensional rule: minimum width of a shape on a layer, minimum spacing on the same and adjacent layers, minimum area, and enclosure / overlap between layers. $W_{\min}$ and $S_{\min}$ change with the layer — upper metals are thick and may be wide, lower ones are thin and must be narrow — so the violation counts of one layout are wildly out of proportion across layers.

The second is the density rule: chemical-mechanical polishing (CMP) wants the fraction of metal and active area inside every window to sit within a band. Too low and the dielectric dishes down; too high and the metal is over-polished. This is why fill is inserted after routing — fill is not there for the circuit, it is there to make this check pass.

The third is the antenna rule: during plasma etch a long wire collects charge like an antenna and dumps it onto the gate oxide. The ratio is metal area over gate area, with a per-layer limit; exceeding it means changing layer during routing, or adding a reverse-biased diode to bleed the charge away.

The fourth kind (not shown separately in the figure) is the latch-up rule: the distance from well and substrate ties to active area, and whether the guard ring closes. It has nothing to do with function, only with whether a transient current can lock the chip up.

Every threshold comes from the process — not from the RTL, not from the synthesis script. So "DRC passes" is an incomplete sentence: change the PDK and the same design swaps its violation list wholesale.

### LVS checks connectivity

LVS does two things: it **extracts** devices and their connections from the GDS (the same geometry parsing PEX does, but keeping only topology), producing a "layout netlist"; then it **compares** that against the original netlist (CDL (circuit description language) / SPICE, from the post-synthesis gate-level netlist).

The comparison is not string matching but equivalence of two graphs: whether the device sets correspond one-to-one (type, $W/L$, parallel multiplicity $m$) and whether the nets map onto each other isomorphically. The failure report has only three kinds:

| Kind | What happened in the layout |
| --- | --- |
| short | two nets that should be separate are joined by a piece of metal |
| open | a net that should be continuous is missing a segment (usually a dropped via) |
| device mismatch | wrong device count or parameters: one extra, one missing, wrong $W/L$ or $m$ |

One caveat: **clean LVS does not mean the circuit is right**. It guarantees "layout = netlist"; if the netlist itself is wrong (bad synthesis, missing constraints, wrong library) LVS will not say a word.

### Side by side

| | DRC | LVS | PEX |
| --- | --- | --- | --- |
| Question | can these shapes be built | is the connectivity what I asked for | how much R and C |
| Input | GDSII + rule deck | GDSII + original netlist | clean GDSII + process files |
| Criterion | width / spacing / density / antenna / latch-up, thresholds per PDK | device sets and net correspondence equivalent | none — the output is a continuous quantity |
| Output | violation list (layer, coordinate, rule id) | difference report (short / open / device mismatch) | SPEF |
| After a failure | fix the layout, re-run DRC | fix layout or netlist, re-run both | fix the process file or model; any geometry change forces a re-run |

The three are independent pieces of evidence and none substitutes for another: passing DRC does not mean the connectivity is right, passing LVS does not mean the RC is accurate, and an accurate RC does not mean the shapes can be manufactured. Signoff wants all three on **the same GDS** — which is why an ECO has to re-run all three.

!!! note "Reference project: three of these are separate modules in RustEDA"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) is a pure-Rust RTL → GDS open-source suite that splits these steps into separate modules: RustDRC (GDS / OASIS → violations), RustLVS (GDS against CDL / SPICE devices), RustRCX (GDS → SPEF / SPICE). Its rule accounting is worth remembering: DRC for one PDK is not a single number but a collection of four rule sets — for IHP SG13G2 the standard profile has 148 rules (main 103, antenna 28, density 15, latch-up 2) and the maximal profile 668; SKY130A has 97 and GF180MCU D 103. The repository states itself that these counts are entries in a rule deck (the PDK's set of rule files): they are neither a coverage percentage nor evidence of agreement with a foundry runset. So "DRC passes" always needs three qualifiers: which PDK, which profile, which rule sets were run.

<figure markdown>
  ![Parasitic extraction: from layout geometry to a parasitic netlist](../assets/figures/pex/pex-01-geometry-to-rc.webp)
  <figcaption markdown="1">Extraction only translates: metal and dielectric geometry from the layout are turned into R, C and coupling capacitance by each layer's electrical rules, producing a parasitic netlist.</figcaption>
</figure>

- Resistance is sheet resistance times length over width; capacitance sums area, fringe and the coupling term looked up from neighbour spacing.
- The output is a parasitic netlist such as SPEF (`R1 net1 net2 12.4`, `C1 net3 0.003p`), consumed by gate-level simulation, timing and power analysis.
- It does not judge geometric legality (DRC does) nor connectivity against the netlist (LVS does).

## Boundaries: what it is not

| Concept | Input | Output | The question it answers |
| --- | --- | --- | --- |
| Parasitic extraction | geometry + process files | SPEF (RC per net) | how much resistance and capacitance do these shapes amount to |
| STA | netlist + Liberty + SDC + SPEF | slack | accumulated along the timing graph, does this path make it |

Extraction does not judge whether a shape is illegal (that is DRC, above), does not check that connectivity matches the netlist (that is LVS), and does not compute slack (that is STA). It supplies the one piece STA needs — the RC of every arc.

That is why it is the first link of the signoff chain: **extraction → STA → power → SI → EM-IR**. If the first link is wrong, every later item returns a beautiful, wrong conclusion. It is one reason "+0.05 ns slack in flow" does not mean signoff passes.

## Why FPGAs have no PEX

An FPGA's routing resources are fixed at the factory: which pip (programmable interconnect point) reaches which switch box, and how much delay that run carries, are all characterised in advance and simply looked up. There is no per-design geometry, so there is no geometry to translate into RC — timing analysis reads pre-characterised delay tables directly.

The price is that accuracy is the vendor's decision and beyond your reach: the tables are typical values plus conservative margin, and real on-die variation can only be absorbed by timing margin. That path is described in [4.1 FPGA versus ASIC](../fpga/fpga-basics/01-inside.md).

<figure markdown>
  ![Three accuracies of parasitic extraction](../assets/figures/pex/pex-02-three-accuracies.webp)
  <figcaption markdown="1">One set of parasitics comes in three accuracies — fast estimate, layout extraction, silicon-calibrated extraction — used for iteration, closure and signoff respectively.</figcaption>
</figure>

- Three quantities: wire resistance $R$ (sheet resistance times length over width), coupling capacitance $C_c$ from neighbours and layers above/below, and capacitance to substrate $C_g$.
- Fast estimates during placement, layout extraction for timing closure after detailed routing, silicon-calibrated extraction for final signoff.
- Signoff checks three things: RC scaling per foundry guidance, coupling capacitance included in crosstalk, and extraction matching the same routing revision.

## Next

Extraction is the "geometry → electrical" translation, and only after it can timing be discussed: how signoff STA consumes this SPEF, which corners and criteria it uses, is [3.5 Signoff and Handoff](signoff/01-two-stages.md); how routing decided this geometry in the first place is [3.4 Routing](routing/01-problem.md).

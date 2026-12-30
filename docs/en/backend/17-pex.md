---
title: Parasitic Extraction (PEX)
description: Extraction translates layout geometry into resistance and capacitance: why it has to follow detailed routing, how its accuracy appears in tiers through the flow, and where it sits in the signoff chain and where it stops.
---

# Parasitic Extraction (PEX)

Synthesis → placement → CTS → routing → **parasitic extraction** → signoff STA / power / SI / EM-IR.

Parasitic extraction (PEX, also written RCX) fills exactly that one slot: it translates layout geometry into a circuit. The input is geometry (DEF or GDSII plus process files), the output is an electrical model (SPEF / DSPF, converted to SDF when a gate-level simulation needs it). It moves no shapes and optimises no path — **it only translates geometry, it does not optimise**.

## Where it sits in the flow

<figure markdown>
  ![synthesis → placement → CTS → routing → PEX → signoff → power → SI → EM-IR, plus the loop after a geometry change](../assets/figures/fig-pex-flow.svg)
  <figcaption markdown="1">PEX sits immediately after routing and hands its SPEF to signoff STA, power, SI and EM-IR. Anything that comes back red returns to ECO (DRC fixes, fill, macro moves); as soon as the geometry changes, last round's extraction is void and the loop restarts at PEX. On this ring PEX is the only node that both depends on geometry and is depended on by everything downstream.</figcaption>
</figure>

Sitting after routing is not a convention but a physical necessity: before routing, layer, width, spacing, and neighbour relationships are all undecided, so there is nothing to translate. Conversely, after any event that changes the geometry, the SPEF computed last round is stale and must be redone — which is why an ECO night in a signoff flow tends to run till morning.

## Inputs and outputs

| Side | Contents |
| --- | --- |
| Input | Geometry: DEF (post-route, pre-GDS) or GDSII (including fill, the most complete); process: layer stack, permittivity, sheet resistance, look-up tables for area and fringe capacitance; libraries: in-cell RC or pin capacitance |
| Output | SPEF or DSPF: each net broken into RC segments (R nodes plus ground and coupling capacitance); converted to SDF only when gate-level simulation needs it |

One geometry usually yields one SPEF per RC corner (Cworst, Cbest, RCworst, RCbest, Typical); how signoff uses each corner is covered in [3.5 Signoff and Handoff](12-signoff.md). The SPEF header states its units (pF, ohm, ns) and the design name — reading the units wrong is the classic "everything looks broken" failure: every delay off by a factor of a thousand, so check units before you check models.

## Accuracy tiers: PEX appears several times

The same action shows up repeatedly through the flow, at different accuracy. Signoff only accepts the last one.

| Stage | Model used | What it is for |
| --- | --- | --- |
| before placement | wireload models or statistical estimates (wire length and capacitance from fanout) | early feasibility, timing budgets |
| after placement, before routing | virtual-route estimates | fast STA, is the direction right |
| after CTS | dedicated extraction of the clock network | skew and whole-tree delay |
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
  <figcaption markdown="1">Left: the metal stack — layers get thicker towards the top, ILD sits between them, the Si substrate at the bottom; changing layers means a different $\rho$ and a different capacitance per unit area. Right: two wires on the same layer — resistance depends only on width $W$ and thickness $T$, capacitance to ground on the distance $H$ to the layers above and below, and coupling capacitance on the spacing $S$. Extraction is exactly this: plug the numbers measured off the layout into the expressions above.</figcaption>
</figure>

!!! note "Why coupling capacitance is listed separately"
    $C_{\text{coupling}}$ does not go to ground, it connects two wires: when the neighbour switches, charge is pushed back and forth on this wire and its delay stretches or shrinks. That is where crosstalk (SI) comes from, and why SI needs a SPEF **with** coupling capacitance rather than a ground-only simplification.

## Boundaries: what it is not

| Concept | Input | Output | The question it answers |
| --- | --- | --- | --- |
| DRC / LVS | GDSII + rule deck | a violation list | is the geometry legal, does connectivity match the netlist |
| Parasitic extraction | geometry + process files | SPEF (RC per net) | how much resistance and capacitance do these shapes amount to |
| STA | netlist + Liberty + SDC + SPEF | slack | accumulated along the timing graph, does this path make it |

The three chain together, they do not replace each other: extraction does not judge whether a shape is illegal (that is DRC) and does not compute slack (that is STA). It supplies the one piece STA needs — the RC of every arc.

That is why it is the first link of the signoff chain: **extraction → STA → power → SI → EM-IR**. If the first link is wrong, every later item returns a beautiful, wrong conclusion. It is one reason "+0.05 ns slack in flow" does not mean signoff passes.

## Why FPGAs have no PEX

An FPGA's routing resources are fixed at the factory: which pip reaches which switch box, and how much delay that run carries, are all characterised in advance and simply looked up. There is no per-design geometry, so there is no geometry to translate into RC — timing analysis reads pre-characterised delay tables directly.

The price is that accuracy is the vendor's decision and beyond your reach: the tables are typical values plus conservative margin, and real on-die variation can only be absorbed by timing margin. That path is described in [4.1 FPGA versus ASIC](../fpga/13-fpga-basics.md).

## Next

Extraction is the "geometry → electrical" translation, and only after it can timing be discussed: how signoff STA consumes this SPEF, which corners and criteria it uses, is [3.5 Signoff and Handoff](12-signoff.md); how routing decided this geometry in the first place is [3.4 Routing](11-routing.md).

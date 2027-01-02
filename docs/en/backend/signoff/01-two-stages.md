---
title: "Signoff: two stages, and freezing the geometry"
description: "Signoff is a two-stage admission check, electrical then physical: why in-flow zero violations do not count, why fill and decap must land before extraction, and the order of the whole chain."
---

# Signoff: two stages, and freezing the geometry

When routing ends the tool says "0 violations", but that claim is worth only so much: it used its own simplified models and only the rules it cares about. Signoff is a separate, independent pass that repeats the same checks with more accurate models.

More precisely, signoff is not one action but a whole set of admission checks before tapeout, in two stages: **Signoff Prep (electrical)**, run after detailed routing and metal fill, answers "does this circuit still hold with real parasitics at real process corners"; **Physical Signoff**, run on the exported GDSII, answers "can this layout be manufactured". Only when both stages are green may the final GDSII be exported and sent to the fab.

Anything red has exactly one decent exit: an ECO (engineering change order) — go back into the design, change it, re-extract, re-run. That is why signoff almost never passes on the first try.

## How the two stages divide the work

<figure markdown>
  ![The two-stage signoff flow](../../assets/figures/signoff/signoff-01-two-stage-flow.webp)
  <figcaption markdown="1">Two stages, serial: electrical must be green before physical starts.</figcaption>
</figure>

- The six electrical checks: RCX (parasitic extraction — turn the layout into R and C per net) → signoff STA (MCMM, multi-corner multi-mode timing) → SI (signal integrity, mostly crosstalk) → power → IR drop (voltage droop on the supply network) → EM (electromigration, where sustained current pushes metal atoms away).
- Any red electrical item leaves one respectable exit: an ECO (engineering change order) — a small change to the netlist or routing that forces re-extraction and a fresh STA run.
- The eight physical checks: GDSII stream-out (the binary layout format sent to the fab) → XOR (a Boolean diff between the old and new layout, proving only the intended shapes changed) → antenna (plasma charge accumulated in manufacturing punching through gate oxide) → DRC (design rule check) → LVS (layout vs schematic) → ERC/PERC (electrical rule check and its programmable version) → LEC (logical equivalence check) → DFM/yield (design for manufacturing).
- Then the manual gate: a tapeout checklist signed item by item; nobody signs, nothing ships.
- The stages are serial, not parallel: the physical side checks the final GDSII, so electrical has to be green first.

| Stage | When it runs | Inputs | The question it answers | What a red item costs |
| --- | --- | --- | --- | --- |
| Signoff Prep (electrical) | after detailed routing and metal fill | SPEF (standard parasitic exchange format, the standard text format for parasitics) + Liberty (cell timing and power models) + SDC (timing constraints) + gate-level netlist | do timing, power, and supply hold under real models | change the netlist or the routing, then re-extract and re-run STA |
| Physical Signoff (physical) | after GDSII export | GDSII + the fab's full rule deck | can these shapes and connections be built | change the layout (fill, diodes, spacing, stubs and other dangling wire segments), re-run DRC/LVS, re-export |

## Why in-flow "0 violations" does not count

In-flow checks are estimates made along the way: a router has to be fast, so it uses simplified RC, sampled rules, and single-corner timing. Signoff tools do not chase speed, they chase accuracy — full-deck DRC, transistor-level LVS, multi-corner STA, solver-grade parasitic extraction.

<figure markdown>
  ![The skeleton of signoff](../../assets/figures/fig-signoff.svg)
  <figcaption markdown="1">The minimal set: six checks, two exits.</figcaption>
</figure>

- A real signoff adds XOR, ERC/PERC, LEC, and DFM on top; see the fifteen numbered items in [3.5.3 The physical side](03-physical.md).

The difference is not "a bit more accuracy" but multiplicative: how many reports one signoff runs is corners times checks times modes.

$$\text{#reports}\approx \#\text{corners}\times\#\text{checks}\times\#\text{modes}$$

A corner is a process/voltage/temperature combination; a mode is a functional mode (normal, test, low power). A dozen timing reports on a mid-size project is normal, which is exactly why signoff needs a scripted flow and a strict report naming scheme.

<figure markdown>
  ![The five questions signoff must answer](../../assets/figures/signoff/signoff-05-five-questions.webp)
  <figcaption markdown="1">Signoff is not running a few reports; it is standing behind five kinds of metric at the same time.</figcaption>
</figure>

- Five questions: timing (slack per corner), power and IR drop, physical verification (DRC/LVS clean), parasitics (RC matching silicon), DFM and yield.
- Three preconditions: one set of data (same netlist, parasitics and constraints), complete corners, and reproducibility from scripts.
- Signoff is not the end: any failing metric sends you back to implementation for another round.

## Freezing the geometry: fill and decap first

The first job of signoff is not to run checks but to make the layout final:

1. **Fill cell / decap (decoupling capacitor: local charge storage that damps supply ripple) insertion**: empty areas are tiled with fill cells and decoupling capacitance so the well and the power rails form continuous paths everywhere and metal density is uniform across the die, as CMP (chemical mechanical polishing, which polishes unevenly when density varies) requires. Once this is done the geometry is frozen — any later functional change drags every earlier step along with it.
2. **Metal fill changes capacitance**: the fill shapes couple to signal wires, so parasitics shift after fill; extraction therefore has to come after it.

Getting this order wrong (extract first, fill later) is the most common systematic mistake in beginner flows: the reports will look wonderful, but they describe a different layout.

<figure markdown>
  ![Fill and decap: metal dummy and decoupling capacitors in the empty area](../../assets/figures/signoff/signoff-09-fill-decap.webp)
  <figcaption markdown="1">Filling is not "covering the blank area" — it satisfies two process constraints at once: metal density and supply stability.</figcaption>
</figure>

- Metal fill connects to nothing; it only pushes each layer's metal density into the CMP window. Too little density means uneven polishing, drifting metal thickness and drifting resistance.
- Fill cells and decaps sit on empty cell sites: a decap holds local charge and damps supply ripple and dynamic IR drop.
- Insertion happens after detailed routing and before GDSII export; reverse the order (extract first, fill later) and every report describes a different layout.
- Fill changes parasitics and density, so re-run RCX → STA → DRC afterwards.


## The order, on one page
<figure markdown>
  ![The order of signoff](../../assets/figures/fig-signoff-order.svg)
  <figcaption markdown="1">Four stages make a signoff: freeze the geometry, extract parasitics, check the electrical side, check the physical side, then review by hand — with the ECO loop catching red items in between.</figcaption>
</figure>

- The extraction chain: routing done → fill / decap (geometry frozen) → RCX / PEX (parasitic extraction) producing SPEF → signoff STA (MCMM) → SI → power → IR drop → EM.
- Any red item goes to ECO (buffer / strap / decap / widen); once changed, extraction is re-run and SPEF is regenerated.
- Only when the electrical side is all green does the physical side start: GDSII stream-out → XOR → antenna → DRC → LVS → ERC / PERC → LEC → DFM / yield.
- The last gate is the manual Tapeout checklist; pass it and the design ships.

Two places in that order must not be swapped: fill before extraction, and LEC after DRC and LVS (LEC works on netlists, not layout, but the netlist it must prove is the final one).

## Next

The electrical side runs six checks, and any red item goes into ECO — [3.5.2 The electrical side](02-electrical.md).

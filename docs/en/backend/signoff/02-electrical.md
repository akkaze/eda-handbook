---
title: "Signoff: the electrical side"
description: "RCX into SPEF, MCMM signoff STA, signal integrity, power, static and dynamic IR drop, electromigration, and ECO as the only exit when one of them goes red."
---

# Signoff: the electrical side

Signoff does not accept in-memory objects, only files. If any of the four inputs is missing or version-mismatched the report is worthless — pairing a `tt` `.lib` with an `ss` SPEF yields slack with no meaning.

- Layout: `write_gds` or `def2gds` expands the DEF (design exchange format: cell coordinates and routing geometry) into a full GDS;
- Netlist: the post-route gate-level netlist (it may carry delays, but LVS needs only topology and device parameters);
- Parasitics: the SPEF (standard parasitic exchange format, the standard text format for parasitics) produced by RCX;
- Constraints and libraries: the SDC (timing constraints) and the `.lib` of the matching corner.

## 1 Parasitic extraction: RCX / PEX

Derive each net's R and C from layout geometry and write the standard SPEF format. Tools are StarRC, Quantus, Calibre xACT, OpenRCX and the like, producing one file per RC corner (an RC corner being one process-fluctuation combination of resistance and capacitance) — Cworst, Cbest, RCworst, RCbest, Typical — for STA to back-annotate corner by corner. Extraction is the first link of the whole electrical chain: if it is wrong, everything after it is wrong. See [3.6 Parasitic Extraction (PEX)](../17-pex.md) for the mechanism and the accuracy tiers.

<figure markdown>
  ![Parasitic extraction: from layout geometry to SPEF](../../assets/figures/signoff/signoff-13-rcx-chain.webp)
  <figcaption markdown="1">The whole electrical signoff chain: layout → R and C → SPEF → STA → slack, with the five RC corners and the common tools at the bottom.</figcaption>
</figure>

**Why signoff STA and in-flow STA disagree** has three causes, all of which matter:

1. **Extraction accuracy**: in-flow numbers often come from area/perimeter formulas, signoff uses field solvers or finer RC tables;
2. **Corner coverage**: signoff runs every process/voltage/temperature combination, in-flow runs one or two;
3. **OCV (on-chip variation) settings**: signoff derates (pessimism factors added to delay) and AOCV/POCV tables are more conservative, or at least finer — the two sets of numbers are not directly comparable.

So "+0.05 ns slack in flow" does not mean signoff passes; you budget margin for it.

## 2 Signoff STA (MCMM)

The difference between signoff STA and in-flow STA is not which command you type but coverage: MCMM (multi-corner multi-mode) demands one timing view per corner and per mode, and setup/hold clean in all of them at once.

| Check | Worst corner | Why |
| --- | --- | --- |
| setup | slow corner SS, low voltage, high temperature | cells and wires slow down, the data path grows, the period does not |
| hold | fast corner FF, high voltage, low temperature | data arrives too early and is still moving after the clock edge |

Two families of criteria: timing looks at WNS / TNS (worst negative slack and total negative slack — the worst path and the sum of all negative slack, both must be zero), electrical rules look at the three DRV classes — max transition, max capacitance, max fanout. How on-chip variation derates get applied, and how much, is covered in [3.7 OCV - On-Chip Variation](../18-ocv.md).

## 3 Signal integrity: SI

Feed the SPEF with **coupling capacitance** plus switching activity, and compute two things: delta delay from coupling noise (a neighbour switching makes this wire's delay stretch or shrink), and glitches (spurs that a downstream flip-flop may capture by mistake). The criterion is not "zero" but "the crosstalk increment fits inside the reserved margin, and no glitch is lethal" — which is why the timing budget sets a slice aside for SI up front.

## 4 Power

Tools are PrimePower, Joules and the like; inputs are the netlist plus VCD/SAIF activity (waveform and activity files that record signal switching); outputs report three terms separately: internal (short-circuit and charging), switching (wire capacitance), and leakage (static). Each is compared against its budget; if any is over, the package and cooling selection no longer holds.

## 5 Static and dynamic IR drop

The metal grid has resistance, so current flow drops voltage. A cell sees less than nominal $V_{DD}$, slows down, and in the worst case a flip-flop simply fails. The metric is how many percent the worst node loses:

| Type | Stimulus | Typical criterion |
| --- | --- | --- |
| static IR drop | average current | drop $< 5\%\,V_{DD}$ |
| dynamic IR drop | transient waveform in the worst switching window | instantaneous drop $< 10\%\,V_{DD}$ |

## 6 Electromigration: EM

**EM** and IR drop are usually lumped together as "power integrity", but the failure mechanisms differ: at high current density, metal atoms are pushed along by the electron flow; over time voids and hillocks form, and the wire opens or shorts. Both reduce to one current-density test:

$$J=\frac{I}{W\cdot T}\le J_{\max}(T,\text{duty})$$

$W$ is wire width, $T$ is metal thickness, and $J_{\max}$ falls as temperature and duty cycle rise. So a wider power grid is not "safe without arithmetic" — raise the temperature and the allowed density drops, which is why signoff checks at the worst temperature. The criterion is a ten-year lifetime limit, evaluated separately for metal lines and for vias.

## ECO: the only exit for a red item

A red item is never "note it and move on"; it is an ECO (engineering change order) — back into the design to insert buffers, add power straps (wide supply bars bridging the grid), add decap, widen metal. Then re-extract parasitics and re-run STA, power, IR, and EM until everything is green.

<figure markdown>
  ![Inserting a buffer to isolate load](../../assets/figures/signoff/signoff-02-buffer-eco.webp)
  <figcaption markdown="1">The most common ECO move is inserting a buffer: the driver now sees a single input, the heavy load hides behind the buffer, the edge steepens, and the arrival time comes earlier.</figcaption>
</figure>

- The price is area, power, and the fact that the new buffer itself enters the delay of the clock and data paths.

!!! warning "Re-extract after every ECO"
    An ECO changes metal, so the geometry changes and the previous SPEF is stale. Reporting "fixed" right after the edit is navigating with an old map — re-extract, re-run STA, and only then export.

<figure markdown>
  ![Power and IR drop bite back at timing](../../assets/figures/signoff/signoff-06-ir-drop.webp)
  <figcaption markdown="1">IR drop bites back at timing: lower voltage → slower cells → setup violations → fixing timing adds switching and power.</figcaption>
</figure>

- Static drop follows average current and reflects the grid's own resistance; dynamic drop follows peak current at clock edges and simultaneous switching.
- Watch three things: power-grid resistance and via count, package and board supply drop, and the interplay of temperature and leakage.
- So IR drop and timing are mutually causal and must close together, never one after the other.

<figure markdown>
  ![The ECO loop: locate, change the netlist or routing, re-extract](../../assets/figures/signoff/signoff-12-eco-loop.webp)
  <figcaption markdown="1">One ECO round is a closed loop: locate the violation → change netlist or routing → re-extract RC → re-run STA, and loop while it is still red.</figcaption>
</figure>

- When: timing violations (swap drive strength, insert a buffer, resize), DRC and antenna red items (local re-route, jumper), LVS mismatch (add a connection, delete an extra device).
- Two kinds: a functional ECO changes logic and must pass LEC; a physical ECO only moves layout and routing, leaving logic untouched.
- Cost: re-work gets more expensive the later it lands — one ECO means re-extraction and a full signoff re-run.
- Rule of thumb: keep the change inside the intended region, then use XOR to confirm nothing else moved.

## Next

Only once the electrical side is green does the geometry itself get checked — [3.5.3 The physical side](03-physical.md).

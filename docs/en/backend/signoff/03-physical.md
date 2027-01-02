---
title: "Signoff: the physical side"
description: "The inputs, criteria and consequences of GDSII stream-out, XOR, antenna, DRC, LVS, ERC/PERC, LEC and DFM, plus the tools each one usually runs on."
---

# Signoff: the physical side

The physical side runs on the streamed-out GDSII (the binary layout format sent to the fab). On one piece of geometry, DRC asks "can it be built", LVS asks "is it the same circuit", ERC/PERC asks "will it survive power-up", and DFM asks "how many will yield". Each item below gives its inputs, its criterion, and what a red result costs.

## 7 GDSII stream-out

Write the final layout as GDSII (or OASIS, a comparable binary layout format). This file is the single physical source of truth; every later check runs against it. A safe practice is to stream out with two independent tools (Magic and KLayout, for example) and diff the two outputs — writer bugs are harder to notice than checker bugs.

## 8 XOR

XOR the current GDS against the previous revision; the differences should be only the fill and ECO edits you intended. XOR is cheap self-defence: it catches shapes lost during export, wires a tool quietly deleted, and cells modified by accident.

<figure markdown>
  ![XOR: layer-by-layer boolean XOR of two GDS versions](../../assets/figures/signoff/signoff-10-xor.webp)
  <figcaption markdown="1">XOR the two layouts layer by layer and read the difference geometry — it checks the picture, not a report headline.</figcaption>
</figure>

- What to compare: exported GDSII against the router GDSII (fill and tap insertion did not touch the circuit), a restarted run against the previous one (the tool is reproducible), and before against after an ECO (the change stayed where intended).
- The criterion: differences may appear only on whitelisted layers (fill, tapcell, welltap — cells placed for process reasons only, such as well ties); a difference on signal wires, power rings or cell placement is a red item.
- Cost of failure: an unconfirmed difference may mean the circuit was quietly modified, and an all-green DRC / LVS is then untrustworthy too.

## 9 Antenna check

Long metal accumulates charge during plasma etch; with nowhere to go, that charge ruptures the gate oxide and leaves damage that never heals. The criterion is the antenna ratio (metal area to connected gate area) staying inside the rule; if it does not, insert an antenna diode (a reverse-biased diode that dumps the accumulated charge into the substrate) to bleed the charge away, or jump to a higher metal layer to break the long run.

## 10 DRC

Run the fab's complete rule deck: minimum width, spacing, enclosure, density, double-patterning colouring, and so on. The criterion is **zero violations**; anything genuinely unfixable needs a waiver backed by the fab's written approval, not a local decision to ignore it.

## 11 LVS

LVS (layout versus schematic) is a **graph isomorphism** test. On one side sits the transistor-level netlist extracted from layout (devices, connections, parameters); on the other sits the source netlist used for synthesis and layout. The tool decides whether these are the same graph with different node numbering.

Formally, there exists a bijection $f$ from layout nodes to schematic nodes that preserves edges:

$$\exists\, f:\;V_{L}\to V_{S}\ \text{bijective},\quad
(u,v)\in E_{L}\iff\bigl(f(u),f(v)\bigr)\in E_{S}$$

Device parameters must also agree within tolerance (width/length ratios, parallel multiplicity). Real tools group devices by type, prune by connectivity degree, then run subgraph matching; a "mismatch" in the report usually means a node with no counterpart, or an extra/missing edge. The usual violations are opens (something unconnected that should connect), shorts (something connected that should not be), device mismatch (wrong type or size), and port swaps (a reversed pin order).

!!! note "Why LVS reports so many false errors"
    Power and ground nets, dummy devices (placed for process and matching, with no circuit function), and substrate contacts are represented differently on the two sides, and the tool needs a setup file to be told "ignore these". That is why the LVS setup (the `netgen` `.tcl`) belongs to the signoff flow just like the DRC deck, and should never be edited casually.

## 12 ERC / PERC

ERC (electrical rule check) and PERC (programmable electrical rule check): floating gates, complete ESD (electrostatic discharge) paths, latch-up guard rings (substrate contact rings around devices) and substrate contacts in place, antenna rules holding across the full chain. None of them change function, but they decide whether the chip survives power-up and whether it still works after a few years.

<figure markdown>
  ![ERC and PERC: is the connection sane](../../assets/figures/signoff/signoff-11-erc-perc.webp)
  <figcaption markdown="1">DRC governs geometry, ERC governs whether the connection makes sense, PERC carries project-specific placement rules — none of the three is optional.</figcaption>
</figure>

- ERC looks at floating inputs, shorted outputs, drive conflicts, substrate and supply paths, unconnected pins and floating nodes.
- PERC (programmable electrical rule check) lets a project write its own rules, such as "these cells may not be adjacent" or "this net may not cross that region".
- Cost of failure: a floating input leaks and sits at an undefined level; a drive conflict draws short-circuit current and can burn silicon.

## 13 Logic equivalence check: LEC

After ECOs, re-synthesis, and clock tree optimisation the netlist no longer corresponds line by line to the original RTL. LEC (Conformal, Formality, EQY) uses formal methods to prove the old and new netlists are point-by-point equivalent in logic, which is how an ECO is prevented from smuggling in an unnoticed functional change.

## 14 DFM / yield

DFM (design for manufacturing) — the last manufacturability layer: is metal density uniform, will CMP (chemical mechanical polishing) leave dishing, are critical vias redundant, are the recommended rules satisfied as far as possible. It produces no violation list; it only moves yield.

## 15 The check matrix: inputs, criteria, consequences

<figure markdown>
  ![The signoff check matrix](../../assets/figures/signoff/signoff-03-check-matrix.webp)
  <figcaption markdown="1">Every check's input, typical criterion, and cost of failure pressed into one quick-reference table.</figcaption>
</figure>

- Any red row goes back to ECO, then re-extraction and a fresh STA run; only an all-green matrix may export the final GDSII.
- The bottom line states why the FPGA flow has no such chain.

<figure markdown>
  ![LVS: extracting a layout netlist and comparing it with the schematic](../../assets/figures/signoff/signoff-04-lvs.webp)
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
  ![The three clean bills of physical verification](../../assets/figures/signoff/signoff-07-physical-verify.webp)
  <figcaption markdown="1">DRC reads geometry, LVS reads the circuit, PEX hands parasitics back to timing; all three must clear before tapeout.</figcaption>
</figure>

- DRC: width, spacing, enclosure, density, antenna — otherwise the shapes cannot be printed faithfully.
- LVS: compare device types, sizes and connectivity; a failure means the layout is not the schematic circuit.
- PEX: emit the R and C netlist that timing and power analysis consume.

## Next

After every count is zero there is still a manual review and a handoff package — [3.5.4 The handoff package and final review](04-handoff.md).

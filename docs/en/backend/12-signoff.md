---
title: Signoff and Handoff
description: Why "zero violations" from the PnR tool does not count: independent DRC, LVS, multi-corner STA, RCX back-annotation, IR drop and antenna checks, plus the package a fab actually receives.
---

# Signoff and Handoff

When routing ends the tool says "0 violations", but that claim is worth only so much: it used its own simplified models and only the rules it cares about. Signoff is a separate, independent pass that repeats the same checks with more accurate models.

Only a clean signoff allows tapeout. This section explains the six checks one by one, then shows what actually gets handed over.

## What signoff is really re-checking

In-flow checks are estimates made along the way: a router has to be fast, so it uses simplified RC, sampled rules, and single-corner timing. Signoff tools do not chase speed, they chase accuracy — full-deck DRC, transistor-level LVS, multi-corner STA, solver-grade parasitic extraction.

<figure markdown>
  ![The six signoff checks](../assets/figures/fig-signoff.svg)
  <figcaption>On the left is the routed layout; the middle six checks each answer one "can this ship" question; on the right there are only two exits — an ECO loop, or a tapeout package. Note the feedback arrow: signoff almost never passes on the first try.</figcaption>
</figure>

## The six checks

| Check | The question it asks | Typical tools | Cost of failing |
| --- | --- | --- | --- |
| DRC | does the geometry satisfy every process rule? | KLayout, Calibre | the fab rejects the data, or yield collapses |
| LVS | is the extracted layout the same circuit as the source netlist? | Netgen, Calibre | the silicon is not the design — scrap |
| STA | do setup and hold pass in every corner? | OpenSTA, PrimeTime | the chip misses its target frequency at some voltage/temperature |
| RCX + post-layout sim | does timing still hold with real parasitics? | OpenRCX, StarRC | optimistic timing, slow paths on silicon |
| IR drop / EM | is power delivery adequate, are current densities legal? | OpenROAD PDN, RedHawk | local voltage collapse, electromigration opens |
| antenna | does long metal rupture the gate oxide? | built into routers, KLayout decks | oxide damage, yield loss, early life failure |

Two more are often listed separately but are equally mandatory: **ERC** (electrical rule check — power/ground shorts, floating inputs) and **DFM** (design for manufacturability — dummy fill, density gradients). Neither changes function; both change yield.

## Power delivery: IR drop and electromigration

They are usually lumped together as "power integrity", but the failure mechanisms differ:

- **IR drop**: the metal grid has resistance, so current flow drops voltage. A cell sees less than nominal $V_{DD}$, slows down, and in the worst case a flip-flop simply fails. The metric is how many percent the worst node loses.
- **EM (electromigration)**: at high current density, metal atoms are pushed along by the electron flow; over time voids and hillocks form, and the wire opens or shorts.

Both reduce to one current-density test:

$$J=\frac{I}{W\cdot T}\le J_{\max}(T,\text{duty})$$

$W$ is wire width, $T$ is metal thickness, and $J_{\max}$ falls as temperature and duty cycle rise. So a wider power grid is not "safe without arithmetic" — raise the temperature and the allowed density drops, which is why signoff checks at the worst temperature.

## RCX: geometry becomes parasitics

Routed metal has resistance and capacitance. RCX (parasitic extraction) derives both from layout geometry, writes the standard SPEF format, and the result is back-annotated into STA:

```text
layout (GDS/DEF) ──RCX──▶ SPEF ──read_spef──▶ STA ──▶ slack
```

Each net is usually reduced to a π model (one series resistor plus capacitance to ground at both ends), and a whole path accumulates delay through the Elmore approximation:

$$t_d=\sum_{k} R_{ik}\,C_k$$

**Why signoff STA and in-flow STA disagree** has three causes, all of which matter:

1. **Extraction accuracy**: in-flow numbers often come from area/perimeter formulas, signoff uses field solvers or finer RC tables;
2. **Corner coverage**: signoff runs every process/voltage/temperature combination, in-flow runs one or two;
3. **OCV settings**: signoff derates and AOCV/POCV tables are more conservative, or at least finer — the two sets of numbers are not directly comparable.

So "+0.05 ns slack in flow" does not mean signoff passes; you budget margin for it.

## The idea behind LVS

LVS (layout versus schematic) is a **graph isomorphism** test. On one side sits the transistor-level netlist extracted from layout (devices, connections, parameters); on the other sits the source netlist used for synthesis and layout. The tool decides whether these are the same graph with different node numbering.

Formally, there exists a bijection $f$ from layout nodes to schematic nodes that preserves edges:

$$\exists\, f:\;V_{L}\to V_{S}\ \text{bijective},\quad
(u,v)\in E_{L}\iff\bigl(f(u),f(v)\bigr)\in E_{S}$$

Device parameters must also agree within tolerance (width/length ratios, parallel multiplicity). Real tools group devices by type, prune by connectivity degree, then run subgraph matching; a "mismatch" in the report usually means a node with no counterpart, or an extra/missing edge.

## Where signoff inputs come from

Signoff does not accept in-memory objects, only files, so internal data must first be exported into standard formats:

- Layout: `write_gds` or `def2gds` expands the DEF's cell coordinates and wires into a full GDS;
- Netlist: the post-route gate-level netlist (it may carry delay annotations, but LVS only needs topology and device parameters);
- Parasitics: the SPEF produced by RCX;
- Constraints and libraries: the SDC and the `.lib` of the matching corner.

Those four file families are the entire input to signoff. If any is missing or version-mismatched, the report is worthless — pairing a `tt` `.lib` with an `ss` SPEF yields slack with no meaning.

## How many reports one signoff runs

Signoff scales multiplicatively, not additively:

$$\text{#reports}\approx \#\text{corners}\times\#\text{checks}\times\#\text{modes}$$

A corner is a process/voltage/temperature combination; a mode is a functional mode (normal, test, low power). A dozen timing reports on a mid-size project is normal, which is exactly why signoff needs a scripted flow and a strict report naming scheme.

!!! note "Why LVS reports so many false errors"
    Power and ground nets, dummy devices, and substrate contacts are represented differently on the two sides, and the tool needs a setup file to be told "ignore these". That is why the LVS setup (the `netgen` `.tcl`) belongs to the signoff flow just like the DRC deck, and should never be edited casually.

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

## Next

The full ASIC path from four lines of RTL to a shippable layout is now complete. The same front end with a different back end is called FPGA: no tapeout, no masks, paid for in resources and frequency. See [4.1 FPGA versus ASIC](../fpga/13-fpga-basics.md).

---
title: "Signoff: the handoff package and final review"
description: "The manual tapeout checklist, the package handed to the fab, one command-line pass over DRC / LVS / STA, why rework gets more expensive the later it is found, and why FPGA has no such chain."
---

# Signoff: the handoff package and final review

Even with every tool green there is a pass that only a human can do, because tools answer "did the rules pass", not "is the handoff correct":

- **Versions aligned**: RTL / netlist / Liberty (cell timing and power models) / LEF (library exchange format: abstracts of the process and the cells) / rule deck (the PDK's set of rule files) / EDA tool versions, all recorded in the handoff log — miss one and nobody can say which inputs produced this GDS;
- **RC tech file (the process electrical tables extraction reads) and SPEF (standard parasitic exchange format)**: the tech file matches the process, the SPEF covers every corner, contains no shorts, and back-annotates without warnings;
- **STA log**: no unconstrained paths, no unexplained silence, SPEF back-annotation confirmed (the log shows how many nets were read);
- **IR / EM logs**: no power domain skipped, toggle rates (signal switching rates, the activity input to power and IR calculation) match the spec (a wrong activity number corrupts both the power and the IR conclusions);
- **DRC waivers**: each one carries written fab approval and maps one-to-one onto the waiver file;
- **LVS soft check**: results match expectations (a soft check lets some "known acceptable" differences through — write down why);
- **Vendor checklists for special IP**: SRAM, PLL, IO, and analog blocks each have their own delivery requirements; go through them item by item.

<figure markdown>
  ![DFM and yield](../../assets/figures/signoff/signoff-08-dfm-yield.webp)
  <figcaption markdown="1">DFM is a probability problem, not a rule problem: a clean DRC means no rule is broken, not that every die works.</figcaption>
</figure>

- Four yield killers: antenna effects, low metal density (uneven CMP, chemical mechanical polishing), narrow notches and lines (lithography breaks), dense via arrays (resistance and reliability).
- Three remedies: diodes or layer jumps to bleed charge, dummy metal (fill shapes connected to nothing) to restore density, wider critical lines and redundant vias.
- Yield falls with defect density and die area — the bigger the die, the lower the yield.

<figure markdown>
  ![Tapeout checklist: manual review after everything is green](../../assets/figures/signoff/signoff-13-tapeout-checklist.webp)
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

That is why signoff is deliberately independent of the PnR (place and route) tool, and why "it should be fine" is not an argument.

!!! warning "Signoff is not a formality"
    Treating signoff as "press the last button" is the most common project mistake. Someone has to read the reports: was each violation fixed, or waived? Is the reason for every waiver in the version log? Those two answers decide whether a chip passed signoff or merely appeared to.

<figure markdown>
  ![Where back-end time actually goes](../../assets/figures/flow/flow-03-time-share.webp)
  <figcaption markdown="1">Most back-end time goes to place-and-route and timing closure; signoff is a small slice yet the likeliest to force re-work.</figcaption>
</figure>

- Indicative split: place and route 35%, timing optimisation and closure 25%, physical verification (DRC/LVS) 18%, parasitic extraction and simulation 14%, power and integrity signoff 8%.
- The first two are about 60% — which is why fast runs and easy edits beat a bigger pile of signoff scripts (numbers vary by project and node, order of magnitude only).

## FPGA and nextpnr: this chain does not exist

Move those fifteen items onto an FPGA and most of them have nowhere to stand: the routing resources are fixed and pre-characterised at the factory, so there is no per-design geometry and therefore no PEX (parasitic extraction); there are no masks, so there is no DRC/LVS/GDSII; there is no custom power grid, so there is no IR or EM.

What "signoff" means for nextpnr shrinks to three things:

1. **Timing closure**: setup and hold clean at the frequency given to `--freq`, no negative slack anywhere in the report;
2. **Resources and congestion**: logic, registers, BRAM (block RAM: the FPGA's embedded memory blocks), and DSP do not overflow, no unrouted nets remain, and the congestion report has no surprises;
3. **Bitstream generation**: `icepack` (iCE40) or `ecppack` (ECP5) turns the routed result into a programmable bitstream — that step is the handoff.

That other path deserves its own walk-through; see [4.1 FPGA versus ASIC](../../fpga/fpga-basics/01-inside.md).

## Next

Two items on this list deserve their own pages: the step that turns geometry into an electrical model is [3.6 Parasitic Extraction (PEX)](../17-pex.md), and where those STA derates come from is [3.7 OCV - On-Chip Variation](../18-ocv.md).

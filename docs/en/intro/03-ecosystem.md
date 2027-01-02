---
title: 1.3 Tools and the Open-Source Ecosystem
description: A task-to-tool table, three ways to obtain the open-source toolchain, what a PDK actually contains, and where open tools are solid, shaky, or not advised.
---

# Tools and the Open-Source Ecosystem

The first two sections described the flow; this one describes the tools that execute it. The EDA market has been split among Synopsys, Cadence, and Siemens EDA for decades, but over the past ten years the open-source side has filled in nearly every link of the chain — with the caveat that coverage stops at 130 nm / 180 nm digital design. When you finish, you should be able to name a commercial and an open-source candidate for every task, get a toolchain installed in half an hour, and know which jobs you should not hand to open tools today.

## Three routes, one tool map

Open-source EDA is not a pile of loose binaries. It is organized around three routes: front end (verification and synthesis), back end (physical implementation), and FPGA (a different back end). Every box in the figure is an executable, and the arrows are the direction data flows:

<figure markdown>
  ![Open-source EDA tool map](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">Count the boxes in each container: six on the front end cover verification and synthesis, seven on the back end cover physical implementation, four under FPGA form a complete alternative back end.</figcaption>
</figure>

## Task-to-tool table

Every task has an answer on both sides; what differs is maturity and coverage. The table follows flow order, and the last column answers one question: can you seriously use the open tool for 130 nm / 180 nm digital design?

| Task | Commercial representative | Open-source representative | Open-source maturity |
|---|---|---|---|
| RTL simulation | VCS / Xcelium / Questa | Icarus Verilog, Verilator | Solid; Verilator compiles to C++, which makes large designs fast to simulate |
| Waveform viewing | Verdi / SimVision | GTKWave, Surfer | Solid |
| Linting | SpyGlass, Questa Lint | Verilator `--lint-only`, svlint | Usable, smaller rule set than commercial |
| Logic synthesis | Design Compiler / Genus | Yosys | Solid; the workhorse of digital standard-cell flows |
| Formal and equivalence checking | VC Formal / JasperGold / Conformal | SymbiYosys, `eqy`, ABC | Usable, suited to small and medium designs |
| Floorplanning and placement | IC Compiler II / Innovus | OpenROAD (RePlAce-style analytical placer) | Solid, reproducible on small designs |
| Clock tree synthesis | CTS in ICC II / Innovus | TritonCTS | Usable |
| Static timing analysis | PrimeTime / Tempus | OpenSTA | Solid, covers the common SDC subset |
| Routing | IC Compiler II / Innovus (NanoRoute) | FastRoute, TritonRoute | Solid |
| DRC / LVS | Calibre / PVS / Pegasus | KLayout, Magic + Netgen | Usable, depends on PDK rule quality |
| Parasitic extraction (RCX) | StarRC / Quantus | the RCX engine in OpenROAD | Usable, accuracy below commercial |
| SPICE simulation (circuit-level simulation that solves device equations) | HSPICE / Spectre | ngspice, Xyce | Solid for small analog circuits |
| FPGA synthesis | Synplify, Vivado synthesis | Yosys (`synth_ice40` / `synth_ecp5` and friends) | Solid |
| FPGA place and route | Vivado / Quartus | nextpnr | Solid; supports iCE40, ECP5, Gowin, Nexus, and more |
| Bitstream generation | vendor tools | IceStorm, prjtrellis | Solid |

!!! tip "A practical test for choosing a toolchain"
    Whether a flow is reproducible has nothing to do with how new the tools are. Ask instead whether "input files + tool version" is enough to rebuild the result. Open tools win here: the version string in a script is the entire dependency, with no license server and no fight over floating licenses.

## Three ways to get the toolchain

| Route | Good for | Cost |
|---|---|---|
| OSS CAD Suite prebuilt bundle | Getting to a working flow today | One archive, on the order of a few hundred MB to 1 GB |
| OpenROAD-flow-scripts (ORFS) | Running the full RTL-to-GDS flow | Long first build, many dependencies |
| Distro packages / build from source | You are missing one or two tools, or want to patch them | Versions may lag upstream |

```bash
# Route one: unpack OSS CAD Suite, source its environment script, and every tool is on PATH
source ./oss-cad-suite/environment
yosys -V                 # Prints something like "Yosys 0.4x (git sha ...)"; exact version varies
iverilog -V              # First line gives a version such as "Icarus Verilog version 12.x"
nextpnr-ice40 --version  # Prints "nextpnr-ice40 0.7 ..." plus a git description

# Route two: distro packages (names as in Debian/Ubuntu; other distros differ)
sudo apt install yosys nextpnr-ice40 iverilog gtkwave

# Route three: the ORFS repository also ships OpenROAD
openroad -version        # Prints something like "OpenROAD v2.x-..." including a git hash
# Use the setup script for prebuilt binaries or the build script for a local build;
# the exact flags are whatever that version's README says
```

If all three commands print a version, your environment is ready. Every lab after this section runs on this toolchain, so the goal is not the newest version but **versions that are compatible along the whole chain**. Mixing tools from different sources produces the classic symptom: synthesis succeeds, then placement reads the netlist and complains about the format.

## The PDK is the key to open-source EDA

However complete the tools are, nothing runs without a technology library. Open designs work because two open PDKs (Process Design Kits) exist: **sky130** (SkyWater 130 nm) and **gf180mcu** (GlobalFoundries 180 nm MCU). A PDK is not a document; it is a set of files describing what the process can do:

| File | Contents | Who reads it |
|---|---|---|
| `.lib` (Liberty) | Cell timing and power lookup models | Synthesis, static timing analysis |
| `.lef` | Cell footprints, pin geometry, usable routing layers | Placement, routing |
| `tech.lef` | Process layer definitions: metal/via width, spacing, direction | Place and route, DRC |
| `.gds` | The real layout geometry of each cell | Layout assembly, LVS, tapeout |
| DRC / LVS rules | Rule scripts for Magic or KLayout | Physical verification |
| SPICE models | Device models and process corners (the library set at the fast or slow process extreme) | ngspice simulation |

One look at the shape of a rule explains why DRC is the most expensive step in the flow — every spacing rule is a pairwise distance test:

$$
\text{violation}(A,B) \iff 0 < d(A,B) < s_{min}
$$

One rule is cheap, but there are thousands of rules and millions of geometries, and every pair of neighboring shapes must be tested. That is why DRC depends on scanline algorithms and hierarchical processing — and why open alternatives at advanced nodes are so hard to build. The PDK file structure and field meanings are unpacked in [3.1 Libraries, Standard Cells, and PDKs](../backend/08-libs-pdk.md).

## Where the open tools stop

Treating "open source can do it" as "open source can do anything" is the other common mistake. Three tiers describe today's reality:

| Direction | Verdict | Notes |
|---|---|---|
| 130 / 180 nm digital standard-cell RTL-to-GDS | Works | Yosys + OpenROAD + sky130/gf180mcu; a reproducible open reference flow exists end to end |
| FPGA (iCE40 / ECP5 / Gowin / Nexus, ...) | Works | Yosys + nextpnr is the default for many teaching boards and open projects |
| Teaching and small-batch tapeout | Works | Tiny Tapeout and OpenLane wrap the flow in templates; sky130 has real tapeout records |
| Analog / mixed-signal | Barely | ngspice + Magic can draw and simulate small blocks; device-model coverage and layout automation are not commercial grade |
| Signoff-grade RCX, EM/IR (electromigration and IR drop — current density in metal and droop on the supply), noise | Barely | OpenRCX extracts, but accuracy and corner coverage still trail commercial signoff |
| DFT (design for test: making internal logic reachable by test patterns) / ATPG | Not advised | No usable open implementation of scan insertion and automatic test-pattern generation |
| Advanced nodes (< 28 nm) | Not advised | No open PDK; rule counts, multi-patterning, and FinFET (fin field-effect transistor) modeling exceed what these tools target |

!!! warning "Do not treat open-flow timing numbers as a signoff conclusion"
    OpenSTA reads the same Liberty files and computes the same slack formulas, so on **method and trend** it is trustworthy. Signoff also depends on extraction accuracy, corner coverage, noise, and OCV (on-chip variation: delay differences across one die) modeling, which is where commercial tools earn their license. For teaching and small tapeouts the open numbers suffice; for a real tapeout, the signoff gate still goes through commercial tools or the foundry's reference flow.

## Community and documentation

Tools change; documentation outlives tutorials. These are real, maintained entry points:

- **Yosys**: manual and command reference on the YosysHQ docs site; `help <command>` inside the interactive shell answers most questions. Its formal companion is SymbiYosys.
- **OpenROAD**: the project docs are split by flow and by engine, and the `OpenROAD-flow-scripts` repository ships runnable designs.
- **nextpnr**: docs are organized per target device (ice40 / ecp5 / gowin / nexus), and each back end has its own constraint file format.
- **OpenLane**: wraps the OpenROAD flow in a configuration-driven template for people who would rather not write a Makefile.
- **Tiny Tapeout**: a teaching-oriented shuttle project; you submit a design rather than a script, and you can follow the whole loop from RTL to GDS to silicon.
- **PDK repositories**: both sky130 and gf180mcu PDKs are public on GitHub, so rule decks and cell libraries are readable.

## Next

That closes Part I. You now know what EDA automates ([1.1](01-what-is-eda.md)), what the flow looks like ([1.2](02-flow-overview.md)), and where the tools come from. The next section starts the main line at the very front: [2.1 RTL and Hardware Description Languages](../frontend/04-rtl.md) — what makes Verilog "synthesizable", and why that single line decides whether any later stage can run at all.

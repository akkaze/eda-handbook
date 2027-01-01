---
title: Acknowledgements
description: Where the material comes from, which licenses the tools use, and how the figures are generated.
hide:
  - navigation
  - toc
---

# Acknowledgements

## Where this handbook comes from

The text, diagrams, and example circuits are original. When writing them, the following projects shaped the structure and supplied public reference material:

- [OpenROAD](https://github.com/The-OpenROAD-Project/OpenROAD): the staging of the back-end flow, its commands, and its report formats;
- [nextpnr](https://github.com/YosysHQ/nextpnr): the FPGA-side vocabulary of packing, placement, and routing;
- [reticle](https://github.com/KarpelesLab/reticle): the reference implementation and measured data behind 4.3, "Why FPGA routing is slow";
- [Yosys](https://github.com/YosysHQ/yosys) and [OpenSTA](https://github.com/parallaxsw/OpenSTA): definitions used in synthesis and timing analysis, and the `Sta` component assembly and incremental update described in 3.3;
- [TritonRoute](https://github.com/The-OpenROAD-Project/OpenROAD): the physical structure, DRV-driven iteration loop, and controller-worker split of detailed routing in 3.4;
- [slang](https://github.com/MikePopoloski/slang): the reference front-end whose four-layer pipeline is shown in 2.1;
- Two Chinese technical writing projects, the RustEDA docs and *Relearning Math with Lean*: chapter rhythm, figure caption style, and site structure.

Tool behaviour changes between versions. Wherever a concrete output appears, the tool version is named; if your numbers differ, trust your local `--version` and the official documentation.

## Tools and licenses

The examples depend only on open-source tools:

| Tool | Role | License |
| --- | --- | --- |
| [Yosys](https://github.com/YosysHQ/yosys) | logic synthesis, formal front end | ISC |
| [Icarus Verilog](https://github.com/steveicarus/iverilog) | event-driven simulation | GPL-2.0 |
| [Verilator](https://github.com/verilator/verilator) | compiled simulation, lint | LGPL-3.0 / Artistic-2.0 |
| [SymbiYosys](https://github.com/YosysHQ/sby) | formal verification driver | ISC |
| [OpenROAD](https://github.com/The-OpenROAD-Project/OpenROAD) | floorplan, placement, CTS, routing | Apache-2.0 |
| [OpenSTA](https://github.com/parallaxsw/OpenSTA) | static timing analysis | GPL-3.0 |
| [KLayout](https://github.com/KLayout/klayout) | layout viewer, DRC / LVS | GPL-3.0 |
| [Magic](http://opencircuitdesign.com/magic/) | layout editing and extraction | BSD-like |
| [ngspice](https://ngspice.sourceforge.io/) | SPICE circuit simulation | BSD-like |
| [nextpnr](https://github.com/YosysHQ/nextpnr) | FPGA place and route | ISC |
| [reticle](https://github.com/KarpelesLab/reticle) | VHDL / Verilog toolchain in Rust with its own FPGA place and route | MIT |
| [Project IceStorm](https://github.com/YosysHQ/icestorm) | iCE40 bitstreams | ISC |
| [Project Trellis](https://github.com/YosysHQ/prjtrellis) | ECP5 bitstreams | ISC |
| [openFPGALoader](https://github.com/trabucayre/openFPGALoader) | board programming | Apache-2.0 |

The examples use open PDKs:

- [SkyWater sky130 PDK](https://github.com/google/skywater-pdk) (Apache-2.0), standard cells `sky130_fd_sc_hd`;
- [GlobalFoundries GF180MCU PDK](https://github.com/google/gf180mcu-pdk) (Apache-2.0).

## About this site

- Built with [MkDocs](https://www.mkdocs.org/) and [Material for MkDocs](https://squidfunk.github.io/mkdocs-material/) (MIT); bilingual support from [mkdocs-static-i18n](https://github.com/ultrabug/mkdocs-static-i18n);
- All structural diagrams are drawn with [Typst](https://typst.app/): node-link figures with [fletcher](https://typst.app/universe/package/fletcher), free geometry (waveforms, bounding boxes) with [CeTZ](https://typst.app/universe/package/cetz). Sources live in `figures/`; `scripts/build.sh` compiles them to SVG;
- Colors and components (cards, group panels, numbered pills) live in `figures/style.typ`, so the whole book restyles from one file;
- Text license: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); code samples: [MIT](https://opensource.org/licenses/MIT).

Issues and pull requests are welcome in the [GitHub repository](https://github.com/akkaze/eda-handbook).

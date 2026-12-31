---
title: An EDA Handbook
description: From one line of RTL to a real chip — a full-flow EDA tutorial and concept manual, with every example runnable on an open-source toolchain.
hide:
  - navigation
---

# An EDA Handbook

This is an introduction to EDA written for people who build hardware. It does not ask you to finish a textbook on semiconductor physics first, and it does not assume a commercial tool license. It starts with four lines of RTL and walks all the way to reading a layout and a timing report, with every step reproducible on your own machine.

## What this handbook tries to solve

The hard part of learning EDA is rarely an algorithm. It is opening a tool for the first time without knowing which command to type, and then staring at numbers on screen without knowing what they mean. Existing material splits into two camps: vendor training slides that assume you are already on a project, and papers and reference manuals that start with analytical placement, Steiner trees, and SAT solving. This handbook reverses the order:

1. First you take a small circuit from RTL to GDSII with open-source tools, and every step leaves a concrete artifact behind;
2. then it explains why that step must exist, what it changed, and how it fails;
3. only at the end do the underlying mechanisms appear — timing equations, wirelength models, graph isomorphism — the ones you are allowed to understand later.

So every chapter is built around **one small goal you can verify immediately**. When you finish a section, you should be able to open a terminal, type that section's commands verbatim, and see the artifact or report the section promised.

## One small circuit, used everywhere

Every example in this handbook shares the same four lines of RTL:

```verilog
module and_or (
    input  wire a, b, c, d, clk,
    output reg  q
);
    wire y = (a & b) | (~c & d);
    always @(posedge clk) q <= y;
endmodule
```

It is small enough to read on one screen, and complete enough to contain combinational logic (AND/OR/NOT), a sequential element (a DFF), and a wire crossing module boundaries. After synthesis it becomes three `nand2` cells, one `inv`, and one `dff`; after place and route it becomes a small rectangle on a layout; after signoff it becomes a set of slack numbers. This handbook is the story of those five cells travelling from text to geometry.

<figure markdown>
  ![The ASIC flow](assets/figures/fig-flow-asic.svg)
  <figcaption markdown="1">The seven stages of digital IC design; the red dashed edges are real re-work loops, not decoration.</figcaption>
</figure>

## Who this is for

- Undergraduates and graduate students who know digital logic and Verilog syntax but have never run a full flow;
- FPGA engineers who want to know what actually happens after synthesis;
- software people moving into hardware who keep getting blocked by words like netlist, liberty, and DEF;
- teachers who want to show students how software builds silicon.

You do not need to be a Linux veteran (the setup lab spells out every command), you do not need commercial EDA tools, and you do not need a tapeout — every lab runs on an open-source toolchain.

## How the handbook is organized

Six parts. Parts I and IV are the map and the comparison; Parts II and III are the main line (front end and back end); Part V is hands-on labs; Part VI is a concept manual you can look things up in.

<div class="grid cards" markdown>

-   **Part I · Meet EDA**

    ---

    What EDA actually automates, the seven stages between an idea and silicon, and the open-source tool landscape available today. No code in this part.

-   **Part II · Front End: RTL to Netlist**

    ---

    The synthesizable subset of RTL, simulation and verification, what synthesis does internally (AIG and technology mapping), and how formal methods prove that the netlist still equals the RTL.

-   **Part III · Back End: Netlist to Layout**

    ---

    Libraries and PDKs, floorplanning and placement, clock trees and timing analysis, routing, and signoff. This is where the EDA algorithms get dense.

-   **Part IV · FPGA: The Other Path**

    ---

    Same front end, different back end: LUTs and configurable interconnect, plus a complete pass through nextpnr.

-   **Part V · Hands-On Labs**

    ---

    Three labs you can copy verbatim: set up the environment, take four lines of RTL to GDS, read a timing report and fix a violation.

-   **Part VI · Concept Manual**

    ---

    Netlist, Liberty, slack, CPPR, HPWL, DRC, LVS — each concept gets a plain-language definition, a diagram, and one formula.

</div>

## Reading conventions

- **Terminology**: Chinese and English are mixed the way practitioners actually speak; technical terms stay in English when that is the common usage.
- **Formulas**: typeset with `$...$` and `$$...$$`, keeping only the ones that explain a phenomenon. No derivations.
- **Commands**: assume bash on Linux or WSL, with tool versions pinned in [setting up the environment](labs/15-setup.md). Comments after each command tell you what you should see.
- **Artifacts**: every section's commands leave files behind (`.v` `.json` `.def` `.gds` `.rpt`). Those files are the evidence for that section and the input to the next one.
- **Numbers**: area, delay, and slack values in this handbook name their source (which library, which tool version). Different versions produce different numbers, but the magnitude and the trend hold.

## Where to start

For the big picture, read [1.2 The whole flow at a glance](intro/02-flow-overview.md); to get your hands dirty right away, jump to [5.1 Setting up the environment](labs/15-setup.md); if a term is blocking you, search the [concept manual](concepts/01-design.md).

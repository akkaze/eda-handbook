---
title: "From RTL to LUTs: timing and choosing"
description: "The three stages Yosys uses to turn RTL into LUTs and flip-flops, why delay is set by LUT depth and interconnect, when an ASIC is unavoidable, and where the two flows differ on turnaround."
---

# From RTL to LUTs: timing and choosing

After mapping to LUTs the remaining questions are all "how fast, and at what price": what sets the delay, when an ASIC becomes unavoidable, and where the two flows differ on turnaround.

## From RTL to LUTs: three stages

FPGA synthesis shares its front half with ASIC synthesis and only changes the destination. Yosys's `synth_ice40` (Yosys is an open-source HDL synthesizer) does roughly three things:

1. **Generic synthesis**: `proc` / `opt` / `fsm` / `memory` turn RTL into a technology-independent gate-level netlist, still made of generic cells such as `$_AND_` and `$_DFF_P_`.
2. **Technology mapping**: it calls `abc -lut 4` to cover the gate network with 4-input lookup tables. The point is not "replace gates with LUTs" but **redrawing the logic boundaries** — the same function can be cut into differently shaped LUT trees, and abc picks one with fewer levels and fewer wires.
3. **Packing**: it merges LUTs and flip-flops that fit into the same logic cell. When a LUT output feeds the flip-flop in the same LC, the signal never leaves the block — the cheapest merge in the whole FPGA timing story.

These destinations are not one road but four branches: combinational logic lands in LUTs and carry chains, flip-flops land in FFs, and memories and multipliers prefer hard blocks.

<figure markdown>
  ![The four FPGA mapping branches: LUT, FF, BRAM, DSP](../../assets/figures/fpga-basics/fpga-map-01-branches.webp)
  <figcaption markdown="1">Combinational logic lands in LUTs and carry chains; memories and multipliers prefer hard blocks.</figcaption>
</figure>

- `$add` → `techmap` to gates → `abc -lut 4` → LUT4 × N plus CARRY4 chains.
- `$dff` → `techmap` to `$_DFF_` → `abc -dff` → FDRE / FDCE, packable into the same CLB.
- `$mem_v2` (say 256×8) → `memory_collect` → a "words / width / efficiency (`min_efficiency=80%`)" rule: a hit becomes BRAM36 / BRAM18, a miss falls back to `memory_map` as a register array plus LUTs.
- `$mul` (say 16×16) → `alumacc` → `$macc_v2` → rules on width / pipelining / sign → DSP48E1 (a DSP block: digital signal processing, a multiplier plus accumulator); anything that fails falls back to logic.
- The physical targets are CLBs (LUT + FF + CARRY), BRAM columns, and DSP columns — hard-block inference is parameter-pattern matching, and anything below the threshold falls back to logic.

<figure markdown>
  ![The FPGA flow](../../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">Note the red dashed edge from route back to place: when routing fails, the flow re-places, exactly like the re-work loop in an ASIC flow.</figcaption>
</figure>

To see this stage yourself, one command is enough:

```bash
# Synthesis only: RTL -> LUT4 + flip-flops
yosys -p "synth_ice40 -top and_or; stat" and_or.v
# the cells list in stat now shows SB_LUT4 and SB_DFF (iCE40 LUT and FF primitives)
# no $_AND_ / $_DFF_P_ left: abc has folded them into LUT truth tables
# exact counts vary with the Yosys version and abc's cover, a couple of LUT4s plus one DFF is normal
```

## Timing: delay comes from LUTs and interconnect

In an ASIC a path delay is roughly cell delay plus wire delay; in an FPGA it is LUT delay plus programmable interconnect delay. Programmable interconnect crosses switch boxes and segmented wires whose resistance and capacitance are far worse than custom metal, so on an FPGA critical path **interconnect usually accounts for more than half of the delay** — the LUT is fast, the detour is what costs. This is the main reason FPGAs run slower than ASICs built in the same generation.

The constraint for one synchronous stage is still the familiar one:

$$
T_{\text{clk}} \;\ge\; T_{\text{clk2q}} + T_{\text{LUT}} + T_{\text{route}} + T_{\text{setup}}, \qquad f_{\max} = \frac{1}{T_{\min}}
$$

Two practical conclusions follow:

- **$f_{\max}$ is a result, not an input.** The tool measures the critical path after place and route and only then tells you how fast this design can run.
- **The frequency you give is a constraint.** In nextpnr (the open-source FPGA placer and router), `--freq 25` means "optimize place and route for 25 MHz"; the tool steers toward that target, but whether it gets there is a question for the report.

One clarification: FPGA clock networks are dedicated (global clock trees), so clock skew is usually small and predictable compared with an ASIC. The hard part is the data path — interconnect delay and congestion.

## When to pick an FPGA, when you must use an ASIC

Reasons to pick an FPGA:

- **Low volume**: tens to thousands of units cannot amortize mask cost;
- **Field upgrades**: the box is already in a customer rack or in the field, and a bug can only be fixed remotely;
- **Prototyping**: bring the system up on an FPGA, validate the architecture and the software stack, and only then decide about silicon;
- **Moving requirements**: the protocol is not frozen, or several variants must be supported at once.

Reasons an ASIC is mandatory:

- **High volume**: the unit cost and power gap is multiplied by production volume;
- **Low power**: battery-powered, wearable, or implantable devices cannot afford FPGA static power;
- **High speed and integration**: tens of GHz SerDes (serializer/deserializer, a high-speed serial link), analog mixed signal, or a CPU and accelerator on the same die;
- **Area sensitivity**: the same logic costs tens of times more area in an FPGA.

One rule of thumb worth keeping: **validate on an FPGA before you tape out.** Nearly every successful ASIC shipped its first working version on an FPGA; going straight to silicon with an unproven architecture is an expensive way to learn.

## How fast, and at which layer

"FPGAs are fast" is usually used at the wrong layer: it can mean the tools run quickly, or it can mean the time from idea to a working board is short. Those are not the same question.

<figure markdown>
  ![First ask which kind of fast you mean](../../assets/figures/fpga-basics/fpga-speed-01-what-kind.webp)
  <figcaption markdown="1">The word "fast" split into two measures: tool runtime (how long one place-and-route takes) and overall turnaround (from a frozen design to a usable result).</figcaption>
</figure>

- FPGA and ASIC answer differently under each, and mixing them produces contradictory conclusions.

<figure markdown>
  ![Pure tool runtime](../../assets/figures/fpga-basics/fpga-speed-02-tool-runtime.webp)
  <figcaption markdown="1">Comparing tool runtime alone: the FPGA toolchain is quicker, but the ASIC side has the higher ceiling. Each curve wins over a range, and the larger the design the more the answer tilts toward ASIC.</figcaption>
</figure>

<figure markdown>
  ![Overall turnaround](../../assets/figures/fpga-basics/fpga-speed-03-turnaround.webp)
  <figcaption markdown="1">On overall turnaround the FPGA wins outright: no masks, no tapeout — a new revision means re-running the tools and re-programming the board, while the ASIC path also carries fabrication and packaging time.</figcaption>
</figure>

<figure markdown>
  ![The root of the difference: problem structure and constraint dimensions](../../assets/figures/fpga-basics/fpga-speed-04-why-different.webp)
  <figcaption markdown="1">The gap is the problem, not the tool quality.</figcaption>
</figure>

- FPGA: combinatorial optimisation over fixed discrete resources (LUTs, FFs, pips) — a discrete, parallelisable search space.
- ASIC: physical optimisation over continuous geometry — real continuous constraints on area, spacing, and timing.

## Next

The last page goes back to the device: why the clock needs its own network, and how a part gets described as a database — [4.1.3 Clock networks and device description](03-clock-arch.md).

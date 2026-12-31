---
title: FPGA versus ASIC
description: What actually sits inside an FPGA — LUTs, flip-flops, carry chains, BRAM, DSP blocks, configurable interconnect — plus a table comparing ASIC versus FPGA on NRE, cost, frequency, and iteration time.
---

# FPGA versus ASIC

Parts I to III ended at a GDSII file: geometry frozen, circuit unchangeable once it leaves the fab. This chapter swaps out the back end. The same RTL is no longer synthesized into standard cells but into lookup tables and flip-flops, and the routing is stored in configuration memory instead of metal — so the same chip can still be reprogrammed after it ships. First, look inside the FPGA; then decide when it is the right choice.

<figure markdown>
  ![The open-source tool map](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">Look at the group on the right: the FPGA path shares Yosys with the ASIC front end and only swaps the back end for nextpnr plus bitstream tools.</figcaption>
</figure>

## 1. What is actually inside an FPGA

An FPGA (field-programmable gate array) can be described in one sentence: **a pile of configurable logic blocks plus a configurable wiring network.** The logic blocks decide what gets computed; the wiring network decides what connects to what. Both are controlled by configuration bits, and those bits come from a single file.

| Resource | Typical form | Role in a circuit |
| --- | --- | --- |
| Lookup table (LUT) | 4-input or 6-input, physically a small SRAM | Any combinational function, replacing AND/OR/NOT gates |
| Flip-flop (FF) | D flip-flop, usually next to a LUT | Sequential element, forms registers |
| Carry chain | Dedicated fast carry path between blocks | Accelerates adders, counters, comparators |
| Block RAM (BRAM) | Dual-port SRAM, a few kbit per block | Buffers, FIFOs, large lookup tables |
| DSP block | Multiplier plus accumulator | Filtering, matrix arithmetic |
| I/O block | Bidirectional pin, several level standards | Interface to the board and external parts |
| Configurable interconnect | Segmented wires plus switch boxes | Connects all of the above as needed |

A LUT and a flip-flop are usually built as a pair called a **logic cell (LC)**: a 4-input LUT followed by an optional D flip-flop. On an iCE40 HX8K that means 7680 logic cells, 32 BRAM blocks, and a few PLLs — the whole device. Take the exact numbers from the datasheet; the package only changes the pin count.

What really separates an FPGA from an ASIC is the **interconnect**. ASIC wiring is fixed metal; in an FPGA every crossing point holds a pass transistor or an SRAM cell, conducting when its configuration bit is 1 and open when it is 0. "Programming the FPGA" really means writing a configuration table into hundreds of thousands of those switches.

### What is inside one tile

An FPGA die is not one uniform block; it is cut into regular rectangles called **tiles**. What a tile contains depends on its type — CLB, IO, BRAM, DSP are different kinds of room. reticle reduces the hierarchy to four nouns: BEL (basic logic element), Tile (container), Pip (programmable interconnect point), and RTBS (bitstream container).

<figure markdown>
  ![Four nouns: BEL, Tile, Pip, RTBS](../assets/figures/reticle/reticle-03-four-nouns.webp)
  <figcaption markdown="1">A BEL declaration is instantiated as one site on every tile of its type (e.g. X3Y5/lc0_lut); a Pip is a directed src wire → dst wire connection, and an empty bits list means it is always on.</figcaption>
</figure>

Laid out flat, the four nouns contain and sit beside each other like this:

<figure markdown>
  ![Device → Tile → BEL / Wire / Pip containment](../assets/figures/reticle/reticle-13-tile-container.webp)
  <figcaption markdown="1">BELs (lookup tables and flip-flops) and Pips (programmable switches) both belong to a Tile; they sit side by side and do not contain one another, meeting only through Wires (routing lines).</figcaption>
</figure>

This containment fixes the granularity of every "position" in the back end: placement puts a Cell into a BEL site inside a Tile, and routing wires between Tiles over Pips.

Drawn as a circuit, those four nouns look like this:

<figure markdown>
  ![Inside a CLB tile: LUT4, DFF, PIPs and tracks](../assets/figures/fig-tile-schematic.svg)
  <figcaption markdown="1">`track_A` enters the tile through a PIP (the small blue square — a programmable switch) and reaches a LUT4 input; the LUT output crosses the internal wire `n` into the DFF, whose `q` returns to `track_Y` through a second PIP. `track_B/C/D` feed the LUT's other three inputs directly, and `clk` arrives on its dedicated network. LUT plus DFF is one BEL; the two PIPs define what this tile can route, and their state is exactly the handful of bits your bitstream stores.</figcaption>
</figure>

Those layers map onto the flow: synthesis decides the logic in a BEL, placement decides which tile and position it occupies, routing decides Pip connections, and bitstream generation merely translates the result into configuration bits.

A tile type is declared once; the grid then instantiates as many copies as it needs:

<figure markdown>
  ![Several tile instances sharing one TileType declaration](../assets/figures/reticle/reticle-14-tiletype-reuse.webp)
  <figcaption markdown="1">The number of tile types is set by the architecture file, not by grid size: a 14×18 grid needs 3 declarations, not 252 copies. Each tile instance is identified by its tile type plus coordinates, e.g. `X3Y5/lc0_lut`.</figcaption>
</figure>

A `TileType`'s fields are the blueprint itself: `name`, `keyword`, `bit_rows / bit_cols`, `wires`, `bels`, `pips`.

### From tile to graph

The router never looks at tiles directly. It follows BEL pin → Wire → Pip → BEL, which yields a **routing graph** to search.

<figure markdown>
  ![The reference chain from BEL pins through wires and pips](../assets/figures/reticle/reticle-15-bel-and-pip.webp)
  <figcaption markdown="1">BEL pins have no direct edge between them: wires and pips sit in between. Capacity lives on wires; "may this connection exist" lives on pips.</figcaption>
</figure>

This also explains the numbers in 4.3: capacity (cap) is how many nets may share one edge — usually 1 in an FPGA — and overuse (over) is usage − cap.

Follow the same chain all the way to a bit: it starts at an architecture declaration and ends at a coordinate.

<figure markdown>
  ![The reference graph Arch → TileType → wires / bels / pips → ConfigBit](../assets/figures/reticle/reticle-16-reference-chain.webp)
  <figcaption markdown="1">One chain links meaning to bits: a BEL's `pins` point at a `WireRef`, its `config` is a `Vec<ConfigEntry>` (`Cell(primitive, bits)` or `Tied(pin, value, bits)`), and a Pip's `bits: Vec<ConfigBit>` converges on the same atom.</figcaption>
</figure>

`ConfigBit` is the single atom shared by BEL configuration and Pip configuration; bitstream generation does nothing more than write bits at those coordinates.

## 2. Why one lookup table can hold any combinational function

There are $2^{2^{n}}$ Boolean functions of $n$ inputs: the inputs have $2^{n}$ combinations, each combination can produce 0 or 1, so there are $2^{2^{n}}$ possible truth tables. For $n = 4$:

$$
2^{2^{4}} = 2^{16} = 65536
$$

In other words, a 4-input combinational function has only about sixty-five thousand possible behaviours, and **a 16-bit SRAM can store any one of them**: write the 16 output bits into the SRAM in truth-table order, wire the 4 inputs to the 4 address lines, and the bit that comes out is the function value.

$$
\text{LUT}_n:\ \{0,1\}^{n} \to \{0,1\}, \qquad \text{storage} = 2^{n}\ \text{bits}
$$

This explains two things. First, why the LUT input count $n$ is a headline device number: larger $n$ absorbs more logic per level, needs fewer hops across interconnect, and runs faster — but storage grows as $2^{n}$, so a 6-input LUT is already 64 SRAM bits. Second, why the FPGA synthesizer does not care whether you wrote `&` or `|`: it all becomes table contents in the end.

## 3. What a bitstream really is

The output of place and route is not a layout but a **bitstream**: a file in the device's fixed format that says, bit by bit, which SRAM bits each LUT holds, which switches in each switch box are closed, and which level standard each I/O uses.

- `.asc` is the text form, one line per group of configuration bits, readable by humans;
- `.bin` / `.bit` is the packed binary that a programmer writes into the chip.

An open-source FPGA flow only works if that format is known. The iCE40 family is the most mature open-source target precisely because Project IceStorm reverse-engineered its bitstream experimentally and published the result as a database; the ECP5 equivalent is Project Trellis. Without that reverse engineering, Yosys and nextpnr could compute the perfect design and still not know which bit to set to 1.

!!! note "Why open source is harder for FPGAs than for ASICs"
    ASIC intermediate formats — netlist, DEF, GDS — are public standards that any vendor's tool can read. An FPGA bitstream is a private binary convention with no documentation. So the first step of an open-source FPGA flow is not writing an algorithm but guessing a format, which is why support concentrates on a few families that have been reverse-engineered cleanly.

## 4. ASIC versus FPGA

| Dimension | ASIC | FPGA |
| --- | --- | --- |
| Non-recurring engineering (NRE) | High: masks, IP, team; tens of millions of dollars at advanced nodes | Low: buy the part; the cost is mostly engineering time |
| Unit cost | Very low at volume, amortized over production | Fixed per part, and above an equivalent ASIC die |
| Maximum frequency | High; logic is customized, no extra load | Low; every signal crosses LUTs and programmable interconnect |
| Power | Low; only the logic you use is powered | High; configuration circuitry adds static and dynamic cost |
| Iteration time | Months; one change means new masks | Minutes to hours; resynthesize and reprogram |
| Reconfigurability | None after fabrication | Field upgradeable, even reconfigurable at run time |
| Typical use | High-volume consumer electronics, phone SoCs, mining | Prototyping, low volume, anything that must be upgraded in the field |

The cost model in one line: with ASIC NRE $C_{\text{NRE}}$, ASIC unit cost $c_{\text{asic}}$, and FPGA unit cost $c_{\text{fpga}}$, the break-even volume is

$$
N^{*} = \frac{C_{\text{NRE}}}{c_{\text{fpga}} - c_{\text{asic}}}
$$

Below $N^{*}$ pick an FPGA, above it pick an ASIC. Real projects also weigh power, size, frequency, and time to market, but this expression explains why "prototype on FPGA, ship as ASIC" is such a common route.

## 5. From RTL to LUTs: three stages

FPGA synthesis shares its front half with ASIC synthesis and only changes the destination. Yosys's `synth_ice40` does roughly three things:

1. **Generic synthesis**: `proc` / `opt` / `fsm` / `memory` turn RTL into a technology-independent gate-level netlist, still made of generic cells such as `$_AND_` and `$_DFF_P_`.
2. **Technology mapping**: it calls `abc -lut 4` to cover the gate network with 4-input lookup tables. The point is not "replace gates with LUTs" but **redrawing the logic boundaries** — the same function can be cut into differently shaped LUT trees, and abc picks one with fewer levels and fewer wires.
3. **Packing**: it merges LUTs and flip-flops that fit into the same logic cell. When a LUT output feeds the flip-flop in the same LC, the signal never leaves the block — the cheapest merge in the whole FPGA timing story.

<figure markdown>
  ![The FPGA flow](../assets/figures/fig-flow-fpga.svg)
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

## 6. Timing: delay comes from LUTs and interconnect

In an ASIC a path delay is roughly cell delay plus wire delay; in an FPGA it is LUT delay plus programmable interconnect delay. Programmable interconnect crosses switch boxes and segmented wires whose resistance and capacitance are far worse than custom metal, so on an FPGA critical path **interconnect usually accounts for more than half of the delay** — the LUT is fast, the detour is what costs. This is the main reason FPGAs run slower than ASICs built in the same generation.

The constraint for one synchronous stage is still the familiar one:

$$
T_{\text{clk}} \;\ge\; T_{\text{clk2q}} + T_{\text{LUT}} + T_{\text{route}} + T_{\text{setup}}, \qquad f_{\max} = \frac{1}{T_{\min}}
$$

Two practical conclusions follow:

- **$f_{\max}$ is a result, not an input.** The tool measures the critical path after place and route and only then tells you how fast this design can run.
- **The frequency you give is a constraint.** `nextpnr --freq 25` means "optimize place and route for 25 MHz"; the tool steers toward that target, but whether it gets there is a question for the report.

One clarification: FPGA clock networks are dedicated (global clock trees), so clock skew is usually small and predictable compared with an ASIC. The hard part is the data path — interconnect delay and congestion.

## 7. When to pick an FPGA, when you must use an ASIC

Reasons to pick an FPGA:

- **Low volume**: tens to thousands of units cannot amortize mask cost;
- **Field upgrades**: the box is already in a customer rack or in the field, and a bug can only be fixed remotely;
- **Prototyping**: bring the system up on an FPGA, validate the architecture and the software stack, and only then decide about silicon;
- **Moving requirements**: the protocol is not frozen, or several variants must be supported at once.

Reasons an ASIC is mandatory:

- **High volume**: the unit cost and power gap is multiplied by production volume;
- **Low power**: battery-powered, wearable, or implantable devices cannot afford FPGA static power;
- **High speed and integration**: tens of GHz SerDes, analog mixed signal, or a CPU and accelerator on the same die;
- **Area sensitivity**: the same logic costs tens of times more area in an FPGA.

One rule of thumb worth keeping: **validate on an FPGA before you tape out.** Nearly every successful ASIC shipped its first working version on an FPGA; going straight to silicon with an unproven architecture is an expensive way to learn.

## 8. How fast, and at which layer

"FPGAs are fast" is usually used at the wrong layer: it can mean the tools run quickly, or it can mean the time from idea to a working board is short. Those are not the same question.

<figure markdown>
  ![First ask which kind of fast you mean](../assets/figures/fpga-basics/fpga-speed-01-what-kind.webp)
  <figcaption markdown="1">The word "fast" split into two measures: tool runtime (how long one place-and-route takes) and overall turnaround (from a frozen design to a usable result). FPGA and ASIC answer differently under each, and mixing them produces contradictory conclusions.</figcaption>
</figure>

<figure markdown>
  ![Pure tool runtime](../assets/figures/fpga-basics/fpga-speed-02-tool-runtime.webp)
  <figcaption markdown="1">Comparing tool runtime alone: the FPGA toolchain is quicker, but the ASIC side has the higher ceiling. Each curve wins over a range, and the larger the design the more the answer tilts toward ASIC.</figcaption>
</figure>

<figure markdown>
  ![Overall turnaround](../assets/figures/fpga-basics/fpga-speed-03-turnaround.webp)
  <figcaption markdown="1">On overall turnaround the FPGA wins outright: no masks, no tapeout — a new revision means re-running the tools and re-programming the board, while the ASIC path also carries fabrication and packaging time.</figcaption>
</figure>

<figure markdown>
  ![The root of the difference: problem structure and constraint dimensions](../assets/figures/fpga-basics/fpga-speed-04-why-different.webp)
  <figcaption markdown="1">The gap is not about which tool is better written but about the problem: an FPGA is a combinatorial optimisation over fixed discrete resources (LUTs, FFs, pips), an ASIC a physical optimisation over continuous geometry — the first has a discrete, parallelisable search space, the second carries real continuous constraints.</figcaption>
</figure>

## 9. Clock networks and BUFG

An FPGA clock does not travel on ordinary routing, and this is where it differs most from an ASIC clock tree.

<figure markdown>
  ![Why a BUFG is inserted](../assets/figures/fpga-clock/fpga-clock-06-why-bufg.webp)
  <figcaption markdown="1">One clock source, two ways to connect it: without a BUFG the four branches each run on their own fabric wire, giving large skew and long delay; with a BUFG they run on the global clock network, which is physically symmetric, so skew is small. The rules below are practical: insert a BUFG when fanout exceeds 8, force one when the target is an MMCM/PLL input, and do not insert one on the MMCM feedback path (CLKFBOUT to CLKFBIN) — keep it direct.</figcaption>
</figure>

<figure markdown>
  ![BUFG: the global clock buffer](../assets/figures/fpga-clock/fpga-clock-07-bufg.webp)
  <figcaption markdown="1">A BUFG feeds the clock into the global clock network laid out at manufacture and fans it out to hundreds of flip-flops. Against an ordinary buffer it uses dedicated global wiring and is physically symmetric, so skew is guaranteed by device structure rather than computed in software; the price is scarcity (about 32 in a 7-series device, for example), and once they are gone no more can be allocated.</figcaption>
</figure>

<figure markdown>
  ![A buffer and a BUFG side by side](../assets/figures/fpga-clock/fpga-clock-08-buffer-vs-bufg.webp)
  <figcaption markdown="1">Six rows separate them: a plain gate circuit that can sit anywhere versus a hard resource at fixed positions; any signal (data, address, reset) versus clocks only; ordinary fabric wiring versus a dedicated symmetric network; skew that follows path length versus skew guaranteed by hardware; unlimited versus limited (32, for example); and the typical use — raising fanout and drive versus fanout above 8 or an MMCM/PLL input. A BUFG trades quantity and flexibility for low skew across the whole device.</figcaption>
</figure>

<figure markdown>
  ![Costs and limits](../assets/figures/fpga-clock/fpga-clock-09-cost-limits.webp)
  <figcaption markdown="1">More buffers is not better: each inserted stage adds its own delay, so over-inserting slows the path; BUFGs are finite and cannot be reallocated once used; and different buffer instances carry process variation that STA must account for from real propagation delay. The two checklists below give the cases to insert (fanout above 8, an MMCM/PLL input, a clock that must cover a large area) and the cases not to (the MMCM feedback path, small fanout on a short path, ordinary data signals).</figcaption>
</figure>

## 10. How a device gets described: from .arch to the in-memory model

So far the FPGA has been taken apart into tiles, BELs, and Pips. A toolchain needs the same thing in machine-readable form: a description of the device. In implementations such as reticle that is a text `.arch` file, parsed into a Rust in-memory model.

<figure markdown>
  ![`.arch` text declarations parsed into the Rust model in `src/fpga/device.rs`](../assets/figures/reticle/reticle-04-arch-to-memory.webp)
  <figcaption markdown="1">A `.arch` file describes one device (e.g. `tile logic keyword logic_tile bits 118 40`); parsing yields the Rust model in `src/fpga/device.rs`: `Arch` as the top container, `TileType` as the blueprint, `BelRole` for roles, `PipDecl` for connections.</figcaption>
</figure>

The text declaration is what humans edit, the in-memory model is what the tools consume, and the two correspond one to one.

Two more fields sit at architecture level and belong to no single tile: they only say how large a grid the description covers and which part numbers it applies to.

<figure markdown>
  ![The Arch structure tree with grid and parts marked](../assets/figures/reticle/reticle-08-arch-grid-parts.webp)
  <figcaption markdown="1">`grid` and `parts` are architecture-level metadata: they are not inside `TileType` and do not take part in BEL or Pip declarations; they only give tile_type instantiation a spatial frame and a device owner.</figcaption>
</figure>

<figure markdown>
  ![A 14-column by 18-row tile grid, (0,0) top-left and (13,17) bottom-right](../assets/figures/reticle/reticle-09-grid.webp)
  <figcaption markdown="1">`grid 14 18` means 14 columns by 18 rows, with `(0, 0)` at the top left and `(13, 17)` at the bottom right; it is just two numbers and carries no logic.</figcaption>
</figure>

<figure markdown>
  ![Several part declarations in one `.arch` sharing the same architecture description](../assets/figures/reticle/reticle-10-parts.webp)
  <figcaption markdown="1">`parts: Vec<String>` takes one part number per line, such as `part "xc7a35t"` and `part "xc7a50t"`: the two share one fabric structure, meaning the same tile type set and grid size.</figcaption>
</figure>

Their division of labour reads well side by side:

<figure markdown>
  ![Type, role, and resource relation for grid and parts](../assets/figures/reticle/reticle-11-grid-vs-parts.webp)
  <figcaption markdown="1">The two play different roles: `grid: (u32, u32)` is the spatial boundary and fixes the coordinate range of tile_types instantiation; `parts: Vec<String>` is the device list, which does not affect resources but limits where the architecture applies.</figcaption>
</figure>

The key line is the last one: neither stores BELs or Pips; both merely provide a container and an index for the logic resources. So "switching to another device" is just switching a `.arch` file — placement, routing, and bitstream generation need no device-specific changes.

## Next

That is the theory. [4.2 A full pass with nextpnr](nextpnr/01-nextpnr.md) walks this chain on the command line: from a JSON netlist to an `.asc`, and then to a `.bin` you can load onto a board.

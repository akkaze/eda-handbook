---
title: "The device, LUTs, and the bitstream"
description: "What is actually inside an FPGA: configurable logic blocks and a configurable interconnect, the anatomy of one tile, how a lookup table holds any combinational function, what a bitstream is, and how all of it differs structurally from an ASIC."
---

# The device, LUTs, and the bitstream

Parts I to III ended at a GDSII file: geometry frozen, circuit unchangeable once it leaves the fab. This chapter swaps out the back end. The same RTL is no longer synthesized into standard cells but into lookup tables and flip-flops, and the routing is stored in configuration memory instead of metal — so the same chip can still be reprogrammed after it ships. First, look inside the FPGA; then decide when it is the right choice.

<figure markdown>
  ![The open-source tool map](../../assets/figures/fig-tools.svg)
  <figcaption markdown="1">Look at the group on the right: the FPGA path shares Yosys with the ASIC front end and only swaps the back end for nextpnr plus bitstream tools.</figcaption>
</figure>

## What is actually inside an FPGA

An FPGA (field-programmable gate array) can be described in one sentence: **a pile of configurable logic blocks plus a configurable wiring network.** The logic blocks decide what gets computed; the wiring network decides what connects to what. Both are controlled by configuration bits, and those bits come from a single file.

| Resource | Typical form | Role in a circuit |
| --- | --- | --- |
| Lookup table (LUT) | 4-input or 6-input, physically a small SRAM | Any combinational function, replacing AND/OR/NOT gates |
| Flip-flop (FF) | D flip-flop, usually next to a LUT | Sequential element, forms registers |
| Carry chain | Dedicated fast carry path between blocks | Accelerates adders, counters, comparators |
| Block RAM (BRAM) | Dual-port SRAM, a few kbit per block | Buffers, FIFOs (first-in first-out queues), large lookup tables |
| DSP block | Multiplier plus accumulator | Filtering, matrix arithmetic |
| I/O block | Bidirectional pin, several level standards | Interface to the board and external parts |
| Configurable interconnect | Segmented wires plus switch boxes | Connects all of the above as needed |

A LUT and a flip-flop are usually built as a pair called a **logic cell (LC)**: a 4-input LUT followed by an optional D flip-flop. On an iCE40 (Lattice's low-power FPGA family) HX8K that means 7680 logic cells, 32 BRAM blocks, and a few PLLs (phase-locked loops, which multiply or divide a clock) — the whole device. Take the exact numbers from the datasheet; the package only changes the pin count.

What really separates an FPGA from an ASIC is the **interconnect**. ASIC wiring is fixed metal; in an FPGA every crossing point holds a pass transistor or an SRAM cell, conducting when its configuration bit is 1 and open when it is 0. "Programming the FPGA" really means writing a configuration table into hundreds of thousands of those switches.

### What is inside one tile

An FPGA die is not one uniform block; it is cut into regular rectangles called **tiles**. What a tile contains depends on its type — CLB (configurable logic block), IO, BRAM, DSP are different kinds of room. reticle reduces the hierarchy to four nouns: BEL (basic logic element, a slot in a tile that holds one primitive), Tile (container), Pip (programmable interconnect point), and RTBS (bitstream container).

<figure markdown>
  ![Four nouns: BEL, Tile, Pip, RTBS](../../assets/figures/reticle/reticle-03-four-nouns.webp)
  <figcaption markdown="1">A BEL declaration is instantiated as one site on every tile of its type (e.g. X3Y5/lc0_lut); a Pip is a directed src wire → dst wire connection, and an empty bits list means it is always on.</figcaption>
</figure>

Laid out flat, the four nouns contain and sit beside each other like this:

<figure markdown>
  ![Device → Tile → BEL / Wire / Pip containment](../../assets/figures/reticle/reticle-13-tile-container.webp)
  <figcaption markdown="1">BELs (lookup tables and flip-flops) and Pips (programmable switches) both belong to a Tile; they sit side by side and do not contain one another, meeting only through Wires (routing lines).</figcaption>
</figure>

This containment fixes the granularity of every "position" in the back end: placement puts a Cell into a BEL site inside a Tile, and routing wires between Tiles over Pips.

Drawn as a circuit, those four nouns look like this:

<figure markdown>
  ![Inside a CLB tile: LUT4, DFF, PIPs and tracks](../../assets/figures/fig-tile-schematic.svg)
  <figcaption markdown="1">`track_A` enters the tile through a PIP (the small blue square — a programmable switch) and reaches a LUT4 input; the LUT output crosses the internal wire `n` into the DFF, whose `q` returns to `track_Y` through a second PIP.</figcaption>
</figure>

- `track_B/C/D` feed the LUT's other three inputs directly, and `clk` arrives on its dedicated network.
- LUT plus DFF (D flip-flop) is one BEL; the two PIPs define what this tile can route, and their state is exactly the handful of bits your bitstream stores.

Those layers map onto the flow: synthesis decides the logic in a BEL, placement decides which tile and position it occupies, routing decides Pip connections, and bitstream generation merely translates the result into configuration bits.

A tile type is declared once; the grid then instantiates as many copies as it needs:

<figure markdown>
  ![Several tile instances sharing one TileType declaration](../../assets/figures/reticle/reticle-14-tiletype-reuse.webp)
  <figcaption markdown="1">The number of tile types is set by the architecture file, not by grid size: a 14×18 grid needs 3 declarations, not 252 copies. Each tile instance is identified by its tile type plus coordinates, e.g. `X3Y5/lc0_lut`.</figcaption>
</figure>

A `TileType`'s fields are the blueprint itself: `name`, `keyword`, `bit_rows / bit_cols`, `wires`, `bels`, `pips`.

### From tile to graph

The router never looks at tiles directly. It follows BEL pin → Wire → Pip → BEL, which yields a **routing graph** to search.

<figure markdown>
  ![The reference chain from BEL pins through wires and pips](../../assets/figures/reticle/reticle-15-bel-and-pip.webp)
  <figcaption markdown="1">BEL pins have no direct edge between them: wires and pips sit in between. Capacity lives on wires; "may this connection exist" lives on pips.</figcaption>
</figure>

This also explains the numbers in 4.3: capacity (cap) is how many nets may share one edge — usually 1 in an FPGA — and overuse (over) is usage − cap.

Follow the same chain all the way to a bit: it starts at an architecture declaration and ends at a coordinate.

<figure markdown>
  ![The reference graph Arch → TileType → wires / bels / pips → ConfigBit](../../assets/figures/reticle/reticle-16-reference-chain.webp)
  <figcaption markdown="1">One chain links meaning to bits: a BEL's `pins` point at a `WireRef`, its `config` is a `Vec<ConfigEntry>` (`Cell(primitive, bits)` or `Tied(pin, value, bits)`), and a Pip's `bits: Vec<ConfigBit>` converges on the same atom.</figcaption>
</figure>

`ConfigBit` is the single atom shared by BEL configuration and Pip configuration; bitstream generation does nothing more than write bits at those coordinates.

## Why one lookup table can hold any combinational function

There are $2^{2^{n}}$ Boolean functions of $n$ inputs: the inputs have $2^{n}$ combinations, each combination can produce 0 or 1, so there are $2^{2^{n}}$ possible truth tables. For $n = 4$:

$$
2^{2^{4}} = 2^{16} = 65536
$$

In other words, a 4-input combinational function has only about sixty-five thousand possible behaviours, and **a 16-bit SRAM can store any one of them**: write the 16 output bits into the SRAM in truth-table order, wire the 4 inputs to the 4 address lines, and the bit that comes out is the function value.

$$
\text{LUT}_n:\ \{0,1\}^{n} \to \{0,1\}, \qquad \text{storage} = 2^{n}\ \text{bits}
$$

This explains two things. First, why the LUT input count $n$ is a headline device number: larger $n$ absorbs more logic per level, needs fewer hops across interconnect, and runs faster — but storage grows as $2^{n}$, so a 6-input LUT is already 64 SRAM bits. Second, why the FPGA synthesizer does not care whether you wrote `&` or `|`: it all becomes table contents in the end.

## What a bitstream really is

The output of place and route is not a layout but a **bitstream**: a file in the device's fixed format that says, bit by bit, which SRAM bits each LUT holds, which switches in each switch box are closed, and which level standard each I/O uses.

- `.asc` is the text form, one line per group of configuration bits, readable by humans;
- `.bin` / `.bit` is the packed binary that a programmer writes into the chip.

An open-source FPGA flow only works if that format is known. The iCE40 family is the most mature open-source target precisely because Project IceStorm reverse-engineered its bitstream experimentally and published the result as a database; the ECP5 (Lattice's mid-range FPGA family) equivalent is Project Trellis. Without that reverse engineering, Yosys (an open-source HDL synthesizer) and nextpnr (an open-source FPGA placer and router) could compute the perfect design and still not know which bit to set to 1.

!!! note "Why open source is harder for FPGAs than for ASICs"
    ASIC intermediate formats — netlist, DEF (design exchange format, the physical database after place and route), GDS (layout geometry) — are public standards that any vendor's tool can read. An FPGA bitstream is a private binary convention with no documentation. So the first step of an open-source FPGA flow is not writing an algorithm but guessing a format, which is why support concentrates on a few families that have been reverse-engineered cleanly.

## ASIC versus FPGA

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

## Next

With the device in view, the next page turns RTL into LUTs and asks when an FPGA is the right choice — [4.1.2 From RTL to LUTs: timing and choosing](02-mapping.md).

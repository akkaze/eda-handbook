---
title: Libraries, Standard Cells, and PDKs
description: Why standard cells share a row height and sit on a site grid, what Liberty and LEF each contain, how a sky130 PDK is laid out, and why one cell's delay varies two to three times across corners.
---

# Libraries, Standard Cells, and PDKs

When synthesis finishes you hold a netlist: three `nand2`, one `inv`, one `dfxtp`. Those are still just names — no size, no delay, no pin location. What gives them a body is the cell library and the process design kit (PDK — the foundry's bundle of process rules, device models, and cell libraries).

This section contains no algorithms. It opens the files the back end actually reads, one at a time: what each file holds, and which step breaks without it.

## Standard cells: logic gates as stackable bricks

A standard cell is a pre-designed logic gate or flip-flop. It is not "some NAND someone drew"; it obeys three hard constraints that make it a brick:

1. **Equal height**: every cell has the same row height, a whole number of routing tracks, so cells can sit side by side in one row;
2. **Site-aligned**: the row is cut into equal-width sites (0.46 µm per site in sky130 `sc_hd`), and a cell's width is an integer multiple of a site, so placement snaps to site boundaries;
3. **Pins on the grid**: pin shapes and locations follow the routing track pitch, so the router can reach them from above or from the side.

Together these three make automatic place and route possible: the tool only has to pick positions on a grid of rows and sites, never redesign geometry.

The trailing number in a cell name is drive strength — not area, not delay:

| Cell | Function | Meaning |
| --- | --- | --- |
| `sky130_fd_sc_hd__nand2_1` | 2-input NAND | weakest drive, narrowest layout |
| `sky130_fd_sc_hd__nand2_2` | 2-input NAND | roughly twice the drive, larger input capacitance |
| `sky130_fd_sc_hd__inv_1` | inverter | `inv_2` / `inv_4` are progressively stronger |
| `sky130_fd_sc_hd__dfxtp_1` | D flip-flop | `df` means D-type, `tp` means a true output (Q only) with rising-edge clock |

In `sky130_fd_sc_hd` the `hd` means high density. The same PDK also ships `hdll` (high density, low leakage), `hs` (high speed), and `ls` (low speed) variants that share row height and track definitions, so they can be mixed. Other PDKs name things very differently; when in doubt read the library documentation, not the name.

<figure markdown>
  ![Inside a standard cell: four transistors, two rails, and a pin](../assets/figures/libs/libs-01-cell-inside.webp)
  <figcaption markdown="1">A NAND2_X1 is four transistors plus the VDD and VSS rails, and the pin position is fixed by the layout; synthesis can pick a cell and place it, never reshape it.</figcaption>
</figure>

- Parallel PMOS on top, series NMOS below — the classic NAND structure, with the function baked in by the foundry.
- The output pin Y sits where the cell layout puts it, on the routing grid, so the router can reach it.
- That is why "changing drive strength" means swapping in a different cell of the same function and another width (`_1` / `_2` / `_4`), not editing this one.

## Liberty: the datasheet of a cell

Liberty (`.lib`) is the text model used for timing and power analysis. It contains no geometry at all — only numbers: area, pin capacitance, delay tables, constraints, power. Every delay the back end reports originates here.
```liberty
cell (sky130_fd_sc_hd__nand2_1) {
  area : 3.7538 ;                        /* layout area, µm² */
  cell_leakage_power : 0.0134 ;          /* static leakage, nW */
  pin (A) {
    direction : input ;
    capacitance : 0.0021 ;               /* input capacitance, pF */
  }
  pin (Y) {
    direction : output ;
    function : "!(A B)" ;
    max_capacitance : 0.05 ;             /* DRV limit */
    timing () {
      related_pin  : "A" ;
      timing_sense : negative_unate ;    /* input rises, output falls */
      cell_rise (delay_template_7x7) {
        index_1 ("0.0015, 0.0067, ...") ;   /* input transition */
        index_2 ("0.0004, 0.0011, ...") ;   /* output load cap */
        values  ("0.0341, 0.0402, ...") ;   /* delay in ns, bilinear */
      }
    }
  }
}

```

Middle rows are elided above and the numbers only show magnitude; a real `.lib` has a dozen timing groups per cell, one rise/fall pair per input-to-output arc.

- **The NLDM (non-linear delay model: delay stored as a 2-D slew/load table and interpolated) table is 7×7**: rows are input transition, columns are output load, and values in between are interpolated linearly. This is the quantified form of "the same NAND is slower when it drives more".
- **Constraint tables** live on flip-flops and latches: `rise_constraint` / `fall_constraint` give setup and hold times, again as 2-D tables.
- **Power** comes in three parts: `internal_power` (internal charging while switching), switching power (computed from pin capacitance and toggle rate, not stored directly), and `cell_leakage_power` (static).

!!! tip "Read the header before the numbers"
    Opening an unfamiliar `.lib`, check the units of `index_1` / `index_2` (ns or ps, pF or fF) and the template name (`7x7`, `7x7x7`). Get the units wrong and every slack (the timing margin, required minus arrival) downstream is off by an order of magnitude.

## LEF: the outline of a cell

LEF (Library Exchange Format) describes geometry and process rules only, never logic. It comes in two flavours:

- **tech LEF**: one file shared by the whole process. It names metal and cut layers, minimum width and spacing, via definitions, and the site and row definitions. The router's DRC (design rule check: layer-by-layer verification that width, spacing, and enclosure are manufacturable) rules mostly come from here.
- **cell LEF**: per-cell abstract view. Only `SIZE` (the boundary), `PIN` (each pin's shape and layer), and `OBS` (obstructions that cannot be routed through). No transistors, no diffusion, no wells.

LEF alone is enough for place and route because every decision the tools make is available in the abstract: how much area the cell occupies, where its pins are, where wires may not go. Full layout detail is only needed for DRC, LVS (layout versus schematic, checking the layout against the netlist it came from), and parasitic extraction. The abstract compresses a full layout into a few dozen lines, which is how a placer can handle hundreds of thousands of cells in a minute.

Once read in, what do those shapes look like inside a tool? Take OpenROAD's OpenDB (OpenROAD's C++ design database, the object model every place-and-route step shares): the library side defines shapes, the design side stores only coordinates and orientation, and geometry is reached indirectly through the master.

<figure markdown>
  ![OpenDB: a geometry object library with table storage](../assets/figures/libs/libs-06-opendb-objects.webp)
  <figcaption markdown="1">The library side `dbLib` defines shapes, the design side `dbBlock` stores only coordinates and orientation, and geometry comes indirectly from `dbMaster`.</figcaption>
</figure>

- Library side (`dbLib`): `dbMaster` (cell type) → `dbMTerm` (library pin) → `dbMPin` (pin geometry) → `dbBox` (`x1 y1 x2 y2`) or `dbPolygon` (`getPoints()`). A macro's physical presence is boundary + `obstruction` + pin geometry.
- Design side (`dbBlock`): `dbInst` stores only `location` / `orient` / a master pointer; `dbITerm` is an instance pin connection; `dbNet` is a net; `dbSBox` is a special routing shape with `width` and `Direction`; `dbWire` is encoded routing data (a byte stream read through a `Decoder`).
- Indirection pays off: one master instantiated a thousand times stores its geometry once, and `dbITerm.getMTerm()` gets the type back.
- Storage is the paged table `dbTable<>`: 128 objects per page, holding the structs themselves rather than pointers. A handle is a 32-bit `dbId` (7 bits of page number, 25 bits of index) that survives save and reload, so cross-lifetime references always use the `dbId`.

## The seven files the back end lives on

<figure markdown>
  ![Three groups of design data and library files](../assets/figures/fig-formats.svg)
  <figcaption markdown="1">The left group is design data you write or synthesis produces; the right group is library data the PDK provides. The middle column — .def, .spef, .gds — is what the back end itself emits along the way. Read it as "who produces, who consumes".</figcaption>
</figure>

| File | Content | Produced by | Consumed by |
| --- | --- | --- | --- |
| `.v` / `.sv` | gate-level netlist, instances and nets | synthesis | placement, STA, LVS |
| `.sdc` | clock period, I/O delays, exceptions | you (or the synthesis script) | STA, CTS, routing optimisation |
| `.lib` | timing and power models (Liberty) | PDK | STA, optimisers |
| `.lef` | layer rules, cell abstracts | PDK | placement, routing |
| `.def` | die boundary, rows, cell coordinates, pins, wires — DEF, design exchange format, the geometry database after place and route | place and route | routing, signoff |
| `.spef` | extracted parasitic R/C, i.e. SPEF (standard parasitic exchange format, one net's resistance and capacitance per line of text) | RCX (parasitic extraction) | post-layout sim, signoff STA |
| `.gds` | full layout geometry | export after routing | DRC, LVS, tapeout (handing the final layout to the foundry) |

<figure markdown>
  ![What GDS, PDK and LEF each hold](../assets/figures/libs/libs-03-gds-pdk-lef.webp)
  <figcaption markdown="1">Three files answer three questions: what gets built, what process builds it, and what a block looks like from outside.</figcaption>
</figure>

- GDSII is the physical layout: polygons, paths and rectangles grouped by layer, with metal, diffusion, poly, vias and contacts.
- The PDK is the process design kit: layer map, design rules (width, spacing, enclosure, density), device and SPICE models, DRC/LVS rules.
- LEF is the abstract view: pin name, direction and position, size and site, pin blockage layers — no internal routing.

## Inside a PDK: the sky130 layout

The open-source `sky130A` PDK is a textbook skeleton that almost every PDK follows with different names:
```text
$PDK_ROOT/sky130A/
├── libs.ref/                    # organised by library: .lib/.lef/.gds per library
│   ├── sky130_fd_sc_hd/         # high-density standard cells (the ones used here)
│   ├── sky130_fd_io/            # IO pad cells
│   └── sky130_fd_sdram/         # SRAM macros (directory names vary between releases)
└── libs.tech/                   # organised by tool: the rules a specific tool eats
    ├── klayout/                 # DRC/LVS decks (.lydrc/.lylvs)
    ├── magic/                   # process files for layout editing and extraction
    ├── netgen/                  # LVS setup
    └── openroad/                # layer maps, RC tables, track definitions

```

`libs.ref` answers "which cells exist"; `libs.tech` answers "what rules those cells must obey". The first is a design resource, the second a process rule set, and the two versions must match.

<figure markdown>
  ![An SRAM compiler: six steps from parameters to layout and models](../assets/figures/libs/libs-02-sram-compiler.webp)
  <figcaption markdown="1">An SRAM is not drawn, it is generated: give it depth, word width, port count and a process library, and the compiler hands back array, periphery, layout, netlist and timing models at once.</figcaption>
</figure>

- Parameter configuration fixes depth, word width, ports, library and voltage domain; the other five steps follow from it.
- The bit cell is chosen per process (the 6T bistable one), and array plus decoding fix the row/column arrangement and how word and bit lines are driven.
- Periphery (sense amps, precharge, read/write control) and layout assembly wrap the array into a hard macro the top level instantiates directly.

<figure markdown>
  ![Why use an RAM compiler such as OpenRAM](../assets/figures/libs/libs-04-ram-compiler-why.webp)
  <figcaption markdown="1">Hand-drawing an SRAM means redrawing bit cells, decoding, precharge, sense amps and write drivers, and one parameter change restarts most of it — which is the problem a compiler solves.</figcaption>
</figure>

- Four pains of hand work: slow from scratch, area and speed fight each other, process traps (antenna, density, CMP — chemical mechanical polishing, which grinds the wafer flat and over- or under-polishes where metal density is uneven), and a parameter change costs a full re-run.
- A compiler generates netlist and layout from depth, word width, port count and node, with DRC/LVS run once, reproducible and traceable from one script.
- The output is still a hard macro: timing, power and physical verification still sign off; only "making it" turns from craft into a repeatable flow.

<figure markdown>
  ![How an OpenRAM SRAM is organised by port](../assets/figures/libs/libs-05-sram-architecture.webp)
  <figcaption markdown="1">An SRAM is organised per port: each port gets its own address decoder, word-line driver, column mux, precharge, sense amplifier and write driver.</figcaption>
</figure>

- The bit-cell array (multi-port cells) is the body; every peripheral circuit serves it.
- Each read/write port has its own address path and `DIN`/`DOUT`, with `#rw` and `#r` fixing the port count.
- Control logic combines `CSe`, `CSb`, `clka`, `WEbw` and `clk` into chip-select and read/write timing.

## Corners: why one cell can be three times slower

A process corner (corner) is a worst-case combination: `tt` (typical-typical), `ss` (slow-slow), `ff` (fast-fast), stacked with temperature and voltage, for example `ss_100C_1v60` or `ff_n40C_1v95`. The two letters say whether NMOS and PMOS are individually slow or fast.

The same NAND can differ by two to three times between `ss` and `ff`, and the reason sits in the saturation current:

$$t_{pd} \propto \frac{C_L V_{DD}}{(V_{DD}-V_{th})^{\alpha}},\qquad \alpha \approx 1.3\sim 2$$

A slow corner lowers $V_{DD}$ and raises $V_{th}$: the numerator shrinks, but the denominator shrinks faster because $V_{DD}-V_{th}$ moves closer to zero, so delay grows. A fast corner does the opposite. The exponent $\alpha$ comes from velocity saturation and is smaller for short-channel devices.

So STA (static timing analysis: no stimulus, just delays accumulated along each path) never runs a single corner: setup (data must be stable before the edge) is checked at the slowest `ss`, hold (data must stay stable after it) at the fastest `ff`, and one design must pass all of them at once. That is the subject of [clock trees and timing analysis](cts-sta/01-clock.md).

<figure markdown>
  ![Capabilities mapped one-to-one onto back-end steps](../assets/figures/flow/flow-04-capability-map.webp)
  <figcaption markdown="1">Four technical capabilities each land on one position in the back-end flow: capabilities and stages correspond one to one.</figcaption>
</figure>

- EDA algorithms → floorplan → placement → CTS → routing, turning a netlist into geometry.
- Process and devices (PDK) → the cell library; abstract modelling (LEF) → the place-and-route interface.
- Verification and signoff (DRC, LVS, STA, and PEX — parasitic extraction, which turns layout geometry into RC) → signoff and GDSII handoff.

## Take a look
```bash
# 1. Where is the PDK? This should print a directory containing sky130A
echo $PDK_ROOT
ls $PDK_ROOT/sky130A/libs.ref/

# 2. The standard-cell .lib files live here; expect tt/ss/ff variants
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/

# 3. The head of nand2_1; you should see cell (...) and area
grep -A3 "cell (sky130_fd_sc_hd__nand2_1)" \
    $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

# 4. The abstract view; expect SIZE followed by several PIN blocks
grep -A4 "^MACRO sky130_fd_sc_hd__nand2_1" \
    $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef

# 5. Version check; it should match whatever your docs assume, or numbers are not comparable
openroad -version

```

!!! note "Numbers move with library and version"
    This section deliberately quotes no delay values: the same cell differs wildly between `tt_025C_1v80` and `ss_100C_1v60`, and sky130 itself has been corrected many times. What you should remember is the **file structure and field meaning**; the numbers belong to the tool's report.

## Next

With the libraries in place, every name in the netlist has a size, a delay, and pin locations. The next question is where each of them stands on the die — placement, the first genuinely optimised step of the back end, in [3.2 Floorplanning and Placement](09-floorplan-place.md).

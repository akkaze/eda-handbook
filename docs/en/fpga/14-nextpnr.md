---
title: A Full Pass with nextpnr
description: From a Yosys JSON netlist and a PCF, run nextpnr-ice40 through packing, placement, and routing, read its timing report, and pack a bitstream for the board.
---

# A Full Pass with nextpnr

The previous chapter described the LUTs and interconnect inside an FPGA; this one makes them run. The tool is nextpnr: it takes a JSON netlist written by Yosys and produces an `.asc` file describing configuration bits. Its three internal stages are exactly the structures from the last chapter, seen through a real tool's log.

## 1. Getting it to run

This group walks from netlist to bitstream: where the tool fits, the constraint file, four commands, and what the three internal stages do.

### Where nextpnr fits

nextpnr is the general-purpose FPGA place-and-route tool maintained by YosysHQ. "General" refers to its architecture (arch) plugin design: one core, many plugins, one per vendor family. It replaced the earlier arachne-pnr and is still under active development.

| Arch plugin | Command | Device family | Constraint format |
| --- | --- | --- | --- |
| iCE40 | `nextpnr-ice40` | Lattice iCE40 (LP/HX/UP) | `.pcf` (physical constraints file) |
| ECP5 | `nextpnr-ecp5` | Lattice ECP5 | `.lpf` (Lattice preference file) |
| Nexus | `nextpnr-nexus` | Lattice Nexus (Certus-Nexus) | `.pdc` |
| Gowin | `nextpnr-himbaechel` | Gowin GW1N / GW2A and similar | `.cst`, passed as `--vopt cst=<file>` |
| Generic | `nextpnr-generic` | Custom or teaching architectures | Defined by the arch plugin |

!!! note "The input is only two things"
    A JSON netlist from Yosys `write_json` (which cells exist, what connects to what) and a constraint file (which port sits on which physical pin, and the clock frequency). No layout, no LEF, no Liberty — FPGA resources are fixed, so there are no cells to choose.

#### One netlist, two exits

Organise the toolchain differently and the arch step moves earlier: right after synthesis you decide who finishes the job. reticle's `synthesize_for` forks exactly there.

<figure markdown>
  ![The reticle FPGA back-end flow: synthesis, export, and the in-house back end](../assets/figures/reticle/reticle-01-backend-flow.webp)
  <figcaption markdown="1">`synthesize_for` flattens the IR, generalises, maps to primitives, maps LUTs, then cleans up and renames, emitting a device-primitive netlist; after that the flow splits into the out path (`export_nextpnr()` / `export_vendor()` handing over to nextpnr or Vivado) and the through path (`place_and_route()` guided by Arch).</figcaption>
</figure>

Both paths share the same primitive netlist; only the finisher differs. The through path still needs `place::place()`, `route::route()`, and `bitstream::generate()`. This chapter walks the out path — nextpnr takes the netlist.

#### What an arch plugin actually holds

"Arch plugin" sounds abstract; concretely it is a device database: every primitive, every wire, every switch, and the bit positions behind them. The implementation above writes it as `.arch` text and parses it into memory.

<figure markdown>
  ![Arch, TileType, BelRole, BramModeLayout, and WireDecl/PipDecl in `device.rs`](../assets/figures/reticle/reticle-05-device-rs-types.webp)
  <figcaption markdown="1">`Arch` holds `parts`, `grid: (width, height)`, and `tile_types: Vec<TileType>`; a `TileType`'s `bit_rows / bit_cols` fix the size of that tile's bit image; `BelRole` is an enum that gives each BEL a semantic role (Lut, Mmcm, Bscan, Icap, and so on).</figcaption>
</figure>

<figure markdown>
  ![A table mapping `.arch` keywords to memory types](../assets/figures/reticle/reticle-06-arch-decl-to-type.webp)
  <figcaption markdown="1">Every `.arch` keyword lands on a type: `device / arch` → `Arch`, `tile` → `TileType`, `wire` → `WireDecl`, `bel` → `BelDecl` (with kind and role), `pip` → `PipDecl`, and `config` / `tied` → `ConfigEntry`.</figcaption>
</figure>

<figure markdown>
  ![The field structure of Arch and TileType](../assets/figures/reticle/reticle-07-arch-tiletype-blueprint.webp)
  <figcaption markdown="1">`.arch` is deliberately flat and members refer to each other by explicit tile type name. A `TileType` holds three kinds of member — `wires`, `bels`, `pips` — and a wire's `span` can cross tiles, as in `span 4 0` extending four tiles in the column direction.</figcaption>
</figure>

<figure markdown>
  ![Tile type counts for three architecture descriptions](../assets/figures/reticle/reticle-12-tiletype-count.webp)
  <figcaption markdown="1">`tile_types.len()` depends only on how many entries the file declares: a synthetic test architecture has exactly 1; the 7-series tilegrid has CLB, IO, BRAM, DSP, and CMT tiles; UltraScale+ adds CAR and clock tiles.</figcaption>
</figure>

So a new device is just a new file: one declaration file is enough, and the Rust types need no device-specific changes. That knowledge is shared by four stages:

<figure markdown>
  ![The device database consumed by placer, router, bitstream generator, and timing analyser](../assets/figures/reticle/reticle-17-four-consumers.webp)
  <figcaption markdown="1">One body of device knowledge, each stage taking what it needs: the placer uses `BelRole` to decide whether a BEL can host a logic type (where to put it), the router builds its resource graph from `PipDecl` (how to connect), the bitstream generator collects `ConfigBit` (which bits to write), and the timing analyser picks a delay model per `BelRole` (how fast each arc is).</figcaption>
</figure>

`Arch` is the single source of device knowledge and all four stages only read it — which is what lets this back end keep device support and algorithms apart.

### Constraints: a PCF for iCE40

A PCF (physical constraints file) holds one constraint per line, simple enough to write by hand. Here is the constraint for this handbook's `and_or`:

```text
# and_or.pcf -- port to physical pin mapping
set_io clk 35
set_io a   36
set_io b   37
set_io c   38
set_io d   39
set_io q   40
```

The pin numbers **must come from your board's schematic**. The numbers above are the values for this handbook's example board; any other board will almost certainly differ, and the classic symptom of a wrong pin is "the bitstream loads fine and nothing happens". The frequency constraint is not in the PCF: it is passed with nextpnr's `--freq` option. That is one difference from ASIC work — an ASIC expresses clocks in SDC, while each FPGA vendor has its own constraint language.

### Four commands

Prepare two source files: `and_or.v` (the four lines of RTL used throughout this handbook) and the `and_or.pcf` above. Then run the following in the same directory:

```bash
# 1) Synthesis: RTL -> gate-level netlist, written as JSON for nextpnr
yosys -p "synth_ice40 -top and_or -json and_or.json" and_or.v
# expect: a "Number of cells" line plus a few SB_LUT4 / SB_DFF entries;
#         and_or.json appears in the directory (tens of KB of text you can open in an editor)

# 2) Place and route: JSON + PCF -> ASC (text form of the configuration bits)
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25
# expect: Device utilisation, then Placing ... cells, then Routing ...,
#         and finally "Max frequency for clock 'clk': ... MHz (PASS at 25.00 MHz)"

# 3) Pack: ASC -> binary bitstream
icepack and_or.asc and_or.bin
# expect: no output on success; and_or.bin is the configuration bitstream

# 4) Load: write the bitstream into the board's configuration flash (board required)
openFPGALoader -b ice40_generic and_or.bin
# expect: the detected cable, IDCODE, and write progress;
#         -b names the board type, and openFPGALoader --detect shows what is connected
```

Three of those options deserve their own explanation:

- `--hx8k` picks the target device. nextpnr must know the exact part because LUT count, BRAM count, and clock networks differ between parts; the spelling is the family name in lower case, e.g. `--up5k`, `--lp8k`.
- `--package ct256` picks the package. The package defines the legal range of pin numbers, so the pins in your PCF must match it. If you are unsure you can omit it and let the tool assign ports freely — in that case the PCF must not contain `set_io`.
- `--freq 25` is a **target frequency constraint** in MHz, used to score timing-driven placement and routing. It does not "set the chip to 25 MHz"; it says "optimize toward 25 MHz and tell me at the end whether you got there".

**You can complete the first three steps without a board.** The flow ends after `icepack`; both `.asc` and `.bin` are artifacts worth keeping, and only step 4 needs hardware. If you cannot even run nextpnr — the machine does not have it, or you only care about synthesis — stopping after step 1 is perfectly reasonable.

#### What actually goes into a bitstream

`.asc` is text and `.bin` is the packed binary, and both carry exactly the same configuration bits. A third container makes the point clearly: generating a bitstream is nothing but translating "configuration meaning" into "bit coordinates".

<figure markdown>
  ![Pip switches, the bits needed by LUT4 and DFF, and ConfigBit as one cell in a tile bitmap](../assets/figures/reticle/reticle-18-configbit-coord.webp)
  <figcaption markdown="1">LUT4 and DFF occupy only the bits that must be set when the primitive is selected, and always-on connections need no configuration bit at all; `ConfigBit (row, col)` is ultimately a single cell of the tile bit image.</figcaption>
</figure>

The bitstream module writes bits by coordinate and never interprets them; all meaning lives in the architecture database.

<figure markdown>
  ![ConfigEntry::Cell / Tied and PipDecl.bits reduced to ConfigBit, plus the RTBS layout](../assets/figures/reticle/reticle-19-configbit-to-bit.webp)
  <figcaption markdown="1">Three semantic sources (`ConfigEntry::Cell`, `ConfigEntry::Tied`, `PipDecl.bits`) reduce to `ConfigBit (row, col)` inside a row-major, low-bit-first tile image; on the right is the RTBS layout — 4-byte magic, 1-byte format version, the device string, the tile count, then per tile its coordinates, keyword, bitmap rows and columns, and `rows × cols / 8` bytes of data.</figcaption>
</figure>

<figure markdown>
  ![Bitstream generation: collecting ConfigBits from the Placement and Pip sets, emitting .asc and RTBS](../assets/figures/reticle/reticle-20-bitstream.webp)
  <figcaption markdown="1">The inputs are the Placement (Cell → Site, such as `INIT`) and each Net's Pip set; collection looks everything up in Arch — `BelDecl.ConfigEntry` supplies the bits a primitive on that BEL needs, `PipDecl.bits` the bits a Pip needs — and lays them out as a `bit_rows × bit_cols` image.</figcaption>
</figure>

Two output forms follow: IceStorm-style `.asc` text, and a binary container with a `magic: RTBS` header (little-endian, row-major, low-bit-first). The generator never needs to understand LUT or Pip semantics; it only writes `ConfigEntry` and `Pip.bits` — which is what `icepack` in step 3 does too, except that it faces a known device format.

### The three internal stages: pack, place, route

The nextpnr log is staged, and each stage corresponds to a concept from the previous chapter:

| Stage | What it does | What the log shows |
| --- | --- | --- |
| pack | Merges LUTs, FFs, and carry chains into device primitives (logic cells, IO cells, BRAM) | `Packing ...` lines, ending with a `Packed logic cells` style count |
| place | Decides which array site each cell occupies; simulated annealing plus timing drive | `Placing N cells`, then annealing progress and a legality check |
| route | Finds a path through the programmable interconnect for every net | `Routing ... arcs`, `Routing complete`, or an unrouted-net count on failure |

Placement is a global optimization problem: shorter connections between cells mean less interconnect delay. nextpnr uses simulated annealing by default, perturbing the placement, evaluating the cost — wirelength and timing together — and accepting or rejecting, until the cost stops improving. `--placer` selects another algorithm, but the legal values differ per arch plugin, so check `nextpnr-ice40 --help`.

Routing is closer to graph search: build a capacity-annotated graph of interconnect resources and search a path for each net. iCE40 ships two routers; `--router router2` is a different algorithm that sometimes does better on congested designs, at the cost of runtime.

<figure markdown>
  ![The FPGA flow](../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">After one run you can map the log back onto this figure: every Info section you saw is one box.</figcaption>
</figure>

Packing decides how hard the later routing will be, so it is worth two more figures.

<figure markdown>
  ![Packing density: a local property of the packing stage](../assets/figures/fpga-pack/fpga-pack-01-density.webp)
  <figcaption markdown="1">Where packing sits, what it emits, how density is defined, and the pin bottleneck.

  - Packing happens after synthesis and before placement: LUTs, FFs, carry chains, and MUXes are pushed into basic physical resources (BELs) such as SLICEs, IO, EBR, and DSP, and the output is which logic cells sit in which BEL; placement then decides coordinates.
  - Density is $\rho(R)=\text{occupied BELs}\div\text{total BELs in region }R$, and can be computed per resource as $\rho_{\text{LUT}}$, $\rho_{\text{FF}}$, $\rho_{\text{pin}}$.
  - The footnote is the point: $\rho_{\text{pin}}$ often becomes the bottleneck before $\rho_{\text{LUT}}$ — logic can be packed very full, but the physical pins that leave the site are limited.
  </figcaption>
</figure>

<figure markdown>
  ![The pin bottleneck: why packing density affects routing](../assets/figures/fpga-pack/fpga-pack-02-pin-bottleneck.webp)
  <figcaption markdown="1">One ECP5 SLICE (numbers illustrative) showing how pin density becomes a hot spot.

  - At low density $\rho=0.25$ a single LUT exits through F0 while the other pins idle, leaving routing loose.
  - At $\rho=1.0$ all four output pins are taken and four nets must leave the same SLICE.
  - Then $\text{pin\_density}(R)=\text{nets leaving }R\div\text{pin\_capacity}(R)$ rises, many nets pour out of one small region, demand over capacity spikes, and it becomes a congestion hot spot.
  </figcaption>
</figure>

The next two figures show why more density is not always better, and how much one netlist can differ between two packings.

<figure markdown>
  ![The two faces of packing density: too sparse and too dense both hurt](../assets/figures/fpga-pack/fpga-pack-03-density-tradeoff.webp)
  <figcaption markdown="1">Three density bands, plus the packing objective that binds area, wirelength, and congestion.

  - Too low ($\rho\approx0.2$) wastes resources, scatters cells, lengthens nets, raises HPWL and the search space, and pushes delay up.
  - Moderate ($\rho\approx0.6-0.8$) balances utilisation against pin pressure, keeps wirelength sane and local congestion controllable, so routing needs fewer negotiation rounds and converges smoothly.
  - Too high ($\rho\approx1.0$) makes pins the bottleneck, concentrates $over(n)$ in a few regions, multiplies negotiation rounds and rip-ups, and degrades timing.
  - The packing objective at the bottom constrains area, wirelength, and congestion at once: $\min\ \lambda_{\text{area}}\cdot\text{used BEL}+\lambda_{\text{wire}}\cdot\text{HPWL}+\lambda_{\text{cong}}\cdot\sum\text{pin\_density}(R)$.
  </figcaption>
</figure>

<figure markdown>
  ![The same netlist, two packings](../assets/figures/fpga-pack/fpga-pack-04-two-packings.webp)
  <figcaption markdown="1">Four LUTs whose outputs must all leave the SLICE: packing A puts all four into SLICE0, squeezing four outputs onto F0–F3, so the exit channel has demand=4 against capacity=2, $over=2$, and the four wires are forced to scatter and detour; packing B splits them across two SLICEs, each needing two exits, so demand=2, capacity=2, $over=0$. Same four LUTs, same nets, and packing B is far easier to route.</figcaption>
</figure>

## 2. Reading the output

Only two things here: how to read a timing report, and how to read a placement image.

### Reading the timing report

Once routing finishes, nextpnr reports the worst achievable frequency per clock domain. The shape of the output is roughly this (numbers are illustrative and change with device, version, and random seed):

```text
Info: Critical path report for clock 'clk' (posedge -> posedge):
Info: curr total
Info: 2.10  2.10  Source clk
Info: 0.35  2.45    Net clk_global (0,0) -> (5,3)
Info: 0.90  3.35    Net $nextpnr_nand2_... (3,4) -> (5,3)
Info: 0.80  4.15    Net $nextpnr_... (7,1) -> (5,3)
Info: 0.60  4.75  Setup and_or.q
Info: Max frequency for clock 'clk': 210.53 MHz (PASS at 25.00 MHz)
```

Read it as two columns: `curr` is the incremental delay of that row, `total` is the accumulated arrival time. `Net` rows are programmable interconnect delay, the `Setup` row is the flip-flop setup time, and the last line converts total delay into a frequency.

- `PASS at 25.00 MHz` in the last line means the `--freq` target was met; `FAIL at ...` means it was not.
- By default a timing failure makes nextpnr exit non-zero without writing a bitstream. Add `--timing-allow-fail` if you want the bitstream first and optimization later.
- For a machine-readable version, pass `--report report.json` (JSON with per-clock $f_{\max}$ and critical paths) and post-process it in a script.

### Looking at the placement

nextpnr can open a GUI (an X server is required; under WSL2 this means WSLg):

```bash
# Re-run with the GUI: inspect cell placement, congestion heat, and the critical path
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --gui

# No window: export SVG instead, handy for documentation or version control
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --placed-svg placed.svg --routed-svg routed.svg
```

`--placed-svg` draws placement only; `--routed-svg` adds the routing. The way to read them: first check whether cells cluster in a few rows (clustering means tightly coupled logic with short wires), then look for dark congestion blocks (dark means that region's interconnect is nearly full, so the router detours or fails outright).

## 3. Against ASIC

The same four stages with two very different resource models — and how that difference decides who fails to converge more often.

### Side by side with OpenROAD

The same four stages, two completely different sets of algorithms and file formats:

| Stage | nextpnr (FPGA) | OpenROAD (ASIC) | Constraint language |
| --- | --- | --- | --- |
| Input | Yosys JSON netlist | LEF + Liberty + gate-level Verilog netlist | PCF / LPF / CST versus SDC |
| Placement | Simulated annealing with a timing-driven cost | Analytical global placement plus legalization | — |
| Clock | Dedicated global clock network, assigned by the tool | Explicit clock tree synthesis (CTS) required | — |
| Routing | Graph search over interconnect; wire resources are discrete and fixed | Global routing plus detailed routing | — |
| Output | `.asc` → `.bin` configuration bitstream | DEF + GDSII layout | — |

The difference worth remembering is **the clock**: an ASIC clock tree is designed, an FPGA clock network is manufactured in advance. That is why nextpnr has no CTS stage and no `set_clock_uncertainty`.

### Placement and routing: who does which part

The last section compared what the *tools* look like. Zoom into the algorithms and the skeletons almost coincide; only one thing really forks — where the resources come from.

<figure markdown>
  ![The division of labour in place and route: a shared skeleton and two branches](../assets/figures/fig-pnr-split.svg)
  <figcaption markdown="1">The upper band is the solve skeleton both flows share; below it the two branches split — the left one may only *choose* among resources that already exist, the right one has to *create* the resources as it goes.</figcaption>
</figure>

- The shared skeleton is five things: a netlist hypergraph view (cell / net / pin), a weighted wirelength objective (HPWL or its quadratic relaxation), A\* routing with history-cost congestion negotiation, a separate legalization stage, and timing-driven weighting of the objective.
- The simplest form of the timing weight is $W(e)=1+\alpha\sum_{p\ni e}c_p^2$, where $c_p$ is the criticality normalized into $[0,1]$ (nextpnr calls it `getCriticalities()`) and $\alpha$ is on the order of 10. Squaring rather than weighting linearly gives near-critical paths overwhelming weight without lifting every path at once.
- The FPGA side is three "no"s: no sizing, no buffer insertion (buffers already in the netlist do not count — the router never creates one), no CTS; even DRC degenerates into a single rule — one wire serves one net.
- That degeneration is also where nextpnr's routing invariants come from: resources are fixed and capacity is 1, so the router must be able to work back from "who took the wire I want" to "who should be ripped up", which is why an arch plugin has to implement calls such as `getConflictingWireWire()`.
- The ASIC side is three "can"s: it can change drive strength, insert buffers, add metal layers, and build the clock tree with CTS on the spot. The feasible region is not given but expanded by the tool — which is also why ASIC iterations are counted in hours to days.

Lay the two side by side and shared versus specific becomes obvious:

| Dimension | Shared (same algorithms) | FPGA only | ASIC only |
| --- | --- | --- | --- |
| Cell view | A hypergraph of cell / net / pin | Cells are device primitives: LUT, FF, BRAM, DSP | Cells are standard cells and macros, hundreds of kinds |
| Placement objective | Weighted wirelength plus timing weight | Assign to a fixed Bel — an assignment problem | Continuous coordinates snapped to row/site, with sizing alongside |
| Legality | A separate legalization stage | `isBelLocationValid()`: discrete, finite, arch-defined | Row alignment, macro spacing, density grids |
| Routing | A\* with history cost and repeated rip-up | Pick a path in a prefabricated wire / pip graph, capacity always 1 | Global plus detailed routing, drawing metal layer by layer, capacity set by track count |
| Clock | Both feed timing analysis | Prefabricated global network, skew fixed by the architecture | Built by CTS, so useful skew is available |
| Physical verification | Both must be manufacturable | Implied by "capacity is 1" | Separate DRC / LVS engines |
| Iteration cost | — | Minutes, so you re-run freely | Hours to days, so trial and error costs money |

!!! note "Reference project: RustEDA's RustROAD walks through all three ASIC “can”s"
    The physical-implementation module of [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) is a pure-Rust open-source ASIC back end, which maps neatly onto the right-hand column above: macro placement uses deterministic simulated annealing with the cost $C=\mathrm{HPWL}+w_1\cdot\mathrm{halo}+w_2\cdot\mathrm{overlap}$ — the same family as nextpnr's placers; global placement switches to ePlace, writing "even density" as an electrostatic field $\min_q W(q)+\lambda\int(\rho-\rho_{\text{target}})^2$ and then legalizing into rows and sites; CTS inserts a clock buffer tree; resize and STA form a violation-driven loop that upsizes, inserts buffers and edits fanout each round, legalizing locally in microseconds and handing over to routing only once DRVs are clear; routing violations are ripped up and rerouted, with a separate antenna loop that inserts diodes or switches layers whenever $AR=A_{\text{metal}}/A_{\text{gate}}\le CAR$ is exceeded.
    What deserves attention is the exit condition of every one of those loops — all of them exit on "cleared", not on "ran N rounds". That is the mirror image of `--timing-allow-fail` in “Reading the timing report”: an FPGA may hand you a bitstream with failing timing, while an ASIC loop refuses to move on until DRVs are clean. Its documentation also states the boundary honestly: full-chip detailed routing is not yet signoff-certified, and the current strategy is "sign off inside each block, assemble at the top with abstracts" — so when we say the tool expands the feasible region, we should say how far.

So nextpnr's `bindBel` / `bindWire` / `bindPip` have something in common: each occupies a resource that **already exists**. An ASIC tool has no matching "occupy" action, only "create" — **an FPGA picks a route through a maze that was built for it, while an ASIC lays the maze down as it routes.**

## 4. Resources and clocks

Back to the device: how much logic this takes, how clock resources get buffered, and how the clock tree and MMCMs are built inside the tool.

### How much of the device does this use

An iCE40 HX8K has 7680 logic cells, 32 blocks of 4 kbit BRAM, and a few PLLs. This handbook's `and_or` synthesizes to two or three LUT4s plus one flip-flop, against a denominator of 7680, so the log will show utilization close to 0%.

!!! tip "Why it barely uses any resources"
    Four lines of RTL describe one 5-input combinational function plus a flip-flop. Five inputs do not fit in one LUT4, so it needs at least two LUT levels — and that is the end of it. With 7680 logic cells the device could hold thousands of such modules. To see what "actually full" looks like, read the utilization and timing reports for a RISC-V soft core such as picorv32.

### Clock resources and automatic buffer insertion

We said above that an FPGA's clock network is manufactured in advance. This section looks at which primitives it is built from, and at when nextpnr inserts buffers for you — every one of these primitives is a fixed resource already present in the device, so the tool only selects and places, it never creates.

<figure markdown>
  ![FPGA buffer primitives: BUFG / BUFR / BUFCE / IOB](../assets/figures/fpga-clock/fpga-clock-01-primitives.webp)
  <figcaption markdown="1">The four primitives differ in reach and in how they are enabled: BUFG is a global clock buffer driving the whole device with symmetric paths and the smallest skew, but there are only a few of them; BUFR covers just its own bank or the neighbouring region and saves BUFG resources; BUFCE adds an enable to the buffer so the clock can be switched dynamically and downstream flip-flops stop toggling; IOB sits at the pin boundary, connecting internal logic to a device pin.</figcaption>
</figure>

With a BUFCE-style primitive available, gating on an FPGA should not be built out of lookup tables: an AND gate made from a LUT introduces unpredictable delay and glitches, and turns one clock into a crowd of local clock networks.

<figure markdown>
  ![How gating is implemented on an FPGA](../assets/figures/fpga-clock/fpga-clock-02-gating-on-fpga.webp)
  <figcaption markdown="1">On the left, the discouraged approach — gating the clock with a LUT-based AND gate; on the right, the recommended one — driving CE into a BUFGCE, which then feeds the downstream flip-flops. The three steps in between are the toolchain's division of labour: synthesis recognises mutually exclusive enables and inserts a clock enable, place and route puts the BUFGCE onto the global clock network, and static timing analysis checks the CE port as part of the clock path. The checklist: the enable must meet setup and hold, one clock domain should share one gating point where possible, and an ordinary signal must not drive several gating cells to form a clock tree.</figcaption>
</figure>

Buffers are not only a clock matter. During routing, nextpnr inserts them by itself:

<figure markdown>
  ![Automatic buffer insertion in nextpnr](../assets/figures/fpga-clock/fpga-clock-03-auto-buffer-loop.webp)
  <figcaption markdown="1">The timing-driven place-and-route loop: placement → routing → the timing analyser evaluating setup and hold; if the target is met routing is done, otherwise automatic buffer insertion takes over — identify the critical path, insert buffers on long wires or high-fanout nodes, re-evaluate timing, and go round again. The `--tmg-ripup` note at the bottom right enables rip-up and re-route for another optimization pass.</figcaption>
</figure>

<figure markdown>
  !["Automatic" happens in three places](../assets/figures/fpga-clock/fpga-clock-04-automation-stages.webp)
  <figcaption markdown="1">Three automatic behaviours: at packing time, I/O buffers are inserted for top-level ports (bypass with `--no-iobs` or `--out-of-context`); during routing, an over-delayed long wire or high-fanout net gets several buffers inserted automatically; during clock handling, a clock signal is promoted to BUFG or BUFR and its placement arranged. None of the three asks the user to instantiate a buffer.</figcaption>
</figure>

<figure markdown>
  ![Automatic insertion versus architecture primitives](../assets/figures/fpga-clock/fpga-clock-05-select-not-create.webp)
  <figcaption markdown="1">What the tool does is pick one primitive from the library the architecture already provides (BUFG, BUFHCE, BUFCE, IOB, BUFR are all fixed resources) and place it where its drive range fits physically — not sprinkle generic buffers onto arbitrary logic paths.</figcaption>
</figure>

So do not go looking for whoever inserted a buffer when reading the log: the buffers that appear after a `--freq` failure were added by the tool. The usual way to intervene is to change the constraint or the device; manual instantiation of primitives is reserved for special cases.

### How the tool builds the clock tree

A clock is not an ordinary net, and the tool runs a separate pipeline for it.

<figure markdown>
  ![The clock tree pipeline](../assets/figures/fpga-clock/fpga-clock-10-clock-pipeline.webp)
  <figcaption markdown="1">Five steps in a row: fanout analysis, then the threshold decision on inserting a buffer (unpacked in the next figure), then the resource check ($\text{used\_bufg}<\text{available\_bufg}$); once it passes, the router steers those buffers onto the global clock network (`RouteOptions::network=GlobalClock`), and finally STA computes real clock delay in propagated mode instead of assuming the clock arrives instantly.</figcaption>
</figure>

<figure markdown>
  ![Fanout analysis: counting clock pins](../assets/figures/fpga-clock/fpga-clock-11-fanout-analysis.webp)
  <figcaption markdown="1">Fanout is not "how many wires are attached" but "how many clock pins are attached": the clock pin of an 8-bit register contributes 8, so $\text{fanout}=1+8+1=10$. The table gives the verdict — `clk_a` with fanout 10 gets a buffer, `clk_b` with fanout 3 does not, and `clk_mmcm` with fanout 1 still does, because its target is an MMCM input (forced).</figcaption>
</figure>

<figure markdown>
  ![Checking global buffer resources](../assets/figures/fpga-clock/fpga-clock-12-bufg-resource-check.webp)
  <figcaption markdown="1">After deciding to insert, resources must allow it: $\text{available\_bufg}=32$ with $\text{used\_bufg}=4$ passes; asking for a 33rd overruns the limit and the tool raises a `NO_GLOBAL_BUFFER` warning. Note it does not quietly fall back to ordinary fabric routing — that would demote a global clock to a local network and let both skew and timing run away; the only exits are fewer clock domains or a larger device.</figcaption>
</figure>

### MMCMs and clock domains

The clock may also come out of an MMCM/PLL, which adds a few more segments to the path.

<figure markdown>
  ![The full MMCM/PLL clock path](../assets/figures/fpga-clock/fpga-clock-13-mmcm-path.webp)
  <figcaption markdown="1">Input side: `clk_in` goes through a BUFG before CLKIN. Output side: CLKOUT0 and CLKOUT1 each pass through their own BUFG before reaching the global network. Feedback side: the CLKFBOUT to CLKFBIN segment gets no BUFG and stays direct — that path exists to align phase, and a buffer in it would only misestimate the phase. The table below maps all three paths to what is (not) inserted.</figcaption>
</figure>

<figure markdown>
  ![Related and unrelated clocks](../assets/figures/fpga-clock/fpga-clock-14-related-clocks.webp)
  <figcaption markdown="1">Two outputs of the same MMCM (83.33 MHz and 166.67 MHz in the figure) differ in frequency but have a fixed phase relationship: they are related clocks, so paths between them are checked as ordinary setup/hold. Outputs of different MMCMs have no fixed phase relationship — unrelated clocks — and the tool neither can nor should time them as one clock, so they are handed to CDC analysis instead.</figcaption>
</figure>

## Next

The flow works, but your machine may not have all the tools yet. [5.1 Setting up the environment](../labs/15-setup.md) installs Yosys, nextpnr, OpenROAD, and KLayout in one pass and gives you a self-check script so you can confirm your versions match this handbook's.

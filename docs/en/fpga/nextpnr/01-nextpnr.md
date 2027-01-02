---
title: "nextpnr: where it fits, and a first pass"
description: "Where nextpnr sits in an open-source FPGA flow, what an arch plugin actually holds, how to write a PCF pin constraint, and the four commands that turn Yosys JSON into an .asc."
---

# nextpnr: where it fits, and a first pass

The previous chapter described the LUTs and interconnect inside an FPGA; this one makes them run. The tool is nextpnr: it takes a JSON netlist written by Yosys and produces an `.asc` file describing configuration bits. Its three internal stages are exactly the structures from the last chapter, seen through a real tool's log.

This page walks from netlist to bitstream: where the tool fits, the constraint file, four commands, and what the three internal stages do.

## Where nextpnr fits

nextpnr is the general-purpose FPGA place-and-route tool maintained by YosysHQ. "General" refers to its architecture (arch) plugin design: one core, many plugins, one per vendor family. It replaced the earlier arachne-pnr and is still under active development.

| Arch plugin | Command | Device family | Constraint format |
| --- | --- | --- | --- |
| iCE40 | `nextpnr-ice40` | Lattice iCE40 (LP/HX/UP) | `.pcf` (physical constraints file) |
| ECP5 | `nextpnr-ecp5` | Lattice ECP5 | `.lpf` (Lattice preference file) |
| Nexus | `nextpnr-nexus` | Lattice Nexus (Certus-Nexus) | `.pdc` |
| Gowin | `nextpnr-himbaechel` | Gowin GW1N / GW2A and similar | `.cst`, passed as `--vopt cst=<file>` |
| Generic | `nextpnr-generic` | Custom or teaching architectures | Defined by the arch plugin |

!!! note "The input is only two things"
    A JSON netlist from Yosys `write_json` (which cells exist, what connects to what) and a constraint file (which port sits on which physical pin, and the clock frequency). No layout, no LEF (library exchange format, a cell's physical abstract), no Liberty (cell timing and power models) — FPGA resources are fixed, so there are no cells to choose.

### One netlist, two exits

Organise the toolchain differently and the arch step moves earlier: right after synthesis you decide who finishes the job. reticle's `synthesize_for` forks exactly there.

<figure markdown>
  ![The reticle FPGA back-end flow: synthesis, export, and the in-house back end](../../assets/figures/reticle/reticle-01-backend-flow.webp)
  <figcaption markdown="1">After synthesis the flow splits into out and through.</figcaption>
</figure>

- `synthesize_for` flattens the IR, maps to primitives and LUTs, then cleans up and renames, emitting a device-primitive netlist. out path: `export_nextpnr()` / `export_vendor()` hand the netlist to nextpnr or Vivado (AMD/Xilinx's FPGA development suite). through path: `place_and_route()` guided by Arch, inside the same tool.

Both paths share the same primitive netlist; only the finisher differs. The through path still needs `place::place()`, `route::route()`, and `bitstream::generate()`. This chapter walks the out path — nextpnr takes the netlist.

### What an arch plugin actually holds

"Arch plugin" sounds abstract; concretely it is a device database: every primitive, every wire, every switch, and the bit positions behind them. The implementation above writes it as `.arch` text and parses it into memory.

<figure markdown>
  ![Arch, TileType, BelRole, BramModeLayout, and WireDecl/PipDecl in `device.rs`](../../assets/figures/reticle/reticle-05-device-rs-types.webp)
  <figcaption markdown="1">`Arch` holds the device, `TileType` the blueprint.</figcaption>
</figure>

- `Arch` carries `parts`, `grid: (width, height)`, and `tile_types: Vec<TileType>`.
- A `TileType`'s `bit_rows / bit_cols` fix the size of that tile's bit image.
- `BelRole` is an enum giving each BEL a semantic role (Lut, Mmcm, Bscan, Icap, …).

<figure markdown>
  ![A table mapping `.arch` keywords to memory types](../../assets/figures/reticle/reticle-06-arch-decl-to-type.webp)
  <figcaption markdown="1">Every `.arch` keyword lands on a type: `device / arch` → `Arch`, `tile` → `TileType`, `wire` → `WireDecl`, `bel` → `BelDecl` (with kind and role), `pip` → `PipDecl`, and `config` / `tied` → `ConfigEntry`.</figcaption>
</figure>

<figure markdown>
  ![The field structure of Arch and TileType](../../assets/figures/reticle/reticle-07-arch-tiletype-blueprint.webp)
  <figcaption markdown="1">`.arch` is deliberately flat and members refer to each other by explicit tile type name.</figcaption>
</figure>

- A `TileType` holds three kinds of member — `wires`, `bels`, `pips` — and a wire's `span` can cross tiles, as in `span 4 0` extending four tiles in the column direction.

<figure markdown>
  ![Tile type counts for three architecture descriptions](../../assets/figures/reticle/reticle-12-tiletype-count.webp)
  <figcaption markdown="1">`tile_types.len()` depends only on how many entries the file declares: a synthetic test architecture has exactly 1; the 7-series tilegrid has CLB, IO, BRAM, DSP, and CMT tiles; UltraScale+ adds CAR and clock tiles.</figcaption>
</figure>

So a new device is just a new file: one declaration file is enough, and the Rust types need no device-specific changes. That knowledge is shared by four stages:

<figure markdown>
  ![The device database consumed by placer, router, bitstream generator, and timing analyser](../../assets/figures/reticle/reticle-17-four-consumers.webp)
  <figcaption markdown="1">One body of device knowledge, four consumers.</figcaption>
</figure>

- Placer: `BelRole` decides whether a BEL can host a logic type — where to put it.
- Router: `PipDecl` builds the resource graph — how to connect.
- Bitstream generator: `ConfigBit` says which bits to write.
- Timing analyser: a delay model per `BelRole` — how fast each arc is.

`Arch` is the single source of device knowledge and all four stages only read it — which is what lets this back end keep device support and algorithms apart.

### The contract between core and plugins

That separation is, concretely, a C++ inheritance chain plus a set of pure virtual functions: the core only calls `ArchAPI`, and a plugin implements it. Swapping devices changes the implementation, not the core.

<figure markdown>
  ![ArchAPI: the core only knows the contract, each architecture implements it](../../assets/figures/nextpnr/nextpnr-01-archapi-contract.webp)
  <figcaption markdown="1">The core on the left only knows the pure virtual `ArchAPI`; the three architectures on the right implement it and register back into the core.</figcaption>
</figure>

- Core side: `BaseCtx` holds the cells and nets tables, and Pack, Placer, and Router all ask `ArchAPI` what a BEL is called, whether a Pip is available, and how to pack / place / route.
- Contract side: `getBelByName()`, `getPipByName()`, `checkBelAvail()`, `checkPipAvail()`, plus the pack / place / route entry points; `BaseArch` supplies default implementations that an architecture may inherit.
- Plugin side: ICE40 (`IceArch` / `IceBel` / `IcePip`), ECP5 (`Ecp5Arch` / `Ecp5Bel`), and UltraScale+ (Xilinx's high-end device family, `UltraScaleArch` / `BelBucket`), each with its own pack / place / route.
- Both sides align names through lightweight `IdString` ids; adding an FPGA means implementing this interface, with no change to the core.

One level further down, the core data structures are layered too: the netlist container at the bottom, the architecture-specific layer in the middle, the final type on top.

<figure markdown>
  ![The inheritance chain and the ArchAPI contract side by side](../../assets/figures/nextpnr/nextpnr-02-inheritance.webp)
  <figcaption markdown="1">`BaseCtx → Arch → Context` is the inheritance chain; `ArchAPI → BaseArch` is the pure virtual contract hanging off it.</figcaption>
</figure>

- `BaseCtx` only carries the netlist: `cells: map<IdString, unique_ptr<CellInfo>>` and `nets: map<IdString, unique_ptr<NetInfo>>`.
- `Arch<ArchRanges>` adds `pack()` / `place()` / `route()` and the four legality checks — the architecture-specific layer; `Context` is the final type, and the entry point the tool hands around.
- `ArchAPI` is the pure virtual interface and `BaseArch` its default implementation: a plugin may implement the contract itself or inherit the defaults, both are legal.
- On the netlist side `CellInfo` / `NetInfo` (with `ports` pointing back at device ports through `PortRef`), on the device side `Bel` / `Pip` / `Wire`, all hanging off `Context`; only the latter changes per device.

## Constraints: a PCF for iCE40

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

## Four commands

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

- `--hx8k` picks the target device. nextpnr must know the exact part because LUT count, BRAM count, and clock networks differ between parts; the spelling is the family name in lower case, e.g. `--up5k` (UltraPlus 5K, another small low-power member of iCE40), `--lp8k`.
- `--package ct256` picks the package. The package defines the legal range of pin numbers, so the pins in your PCF must match it. If you are unsure you can omit it and let the tool assign ports freely — in that case the PCF must not contain `set_io`.
- `--freq 25` is a **target frequency constraint** in MHz, used to score timing-driven placement and routing. It does not "set the chip to 25 MHz"; it says "optimize toward 25 MHz and tell me at the end whether you got there".

**You can complete the first three steps without a board.** The flow ends after `icepack` (the small utility that packs the text `.asc` into a binary `.bin`); both `.asc` and `.bin` are artifacts worth keeping, and only step 4 needs hardware. If you cannot even run nextpnr — the machine does not have it, or you only care about synthesis — stopping after step 1 is perfectly reasonable.

## Next

The commands run, but what a bitstream holds and what the three internal stages do is the next page — [4.2.2 Bitstream and the three internal stages](02-bitstream.md).

---
title: Figures: the reticle back end
description: Thirty-one reference slides illustrating reticle's FPGA back end in pipeline order — the architecture database (.arch / parts / grid / TileType), placement, routing, ConfigBit, and bitstream generation — then the front end's unified IR, toolchain, and timing model.
---

# Figures: the reticle back end

This page collects the reference slides behind [4.3 Why FPGA Routing Is Slow](routing-slow.md): the FPGA back-end walkthrough of [reticle](https://github.com/KarpelesLab/reticle) (KarpelesLab). The images keep the author's original layout and colouring (some slides are dark-themed, some light), and they follow the pipeline: how the architecture database describes a device, then placement, routing, and finally configuration bits and bitstream. Note that the artwork inside the images is Chinese; the prose here translates what matters.

## The whole flow: two exits, one netlist

<figure markdown>
  ![The reticle FPGA back-end flow: synthesis, export, and the in-house back end](../assets/figures/reticle/reticle-01-backend-flow.webp)
  <figcaption>`synthesize_for` flattens the IR, generalises, maps to primitives, maps LUTs, then cleans up and renames, emitting a device-primitive netlist; after that the flow splits into the out path (`export_nextpnr()` / `export_vendor()` handing over to nextpnr or Vivado) and the through path (`place_and_route()` guided by Arch).</figcaption>
</figure>

Both paths share the same primitive netlist; only the finisher differs. The through path still needs `place::place()`, `route::route()`, and `bitstream::generate()` before it has a Bitstream.

This one adds how those exits are organised in code: both paths share the same unified IR.

<figure markdown>
  ![The reticle code architecture](../assets/figures/reticle/reticle-28-code-architecture.webp)
  <figcaption>Four layers: the input layer takes Verilog-2005 / SystemVerilog and VHDL-2008; the front-end layer does lexing, parsing, semantics, and elaboration, lowering both languages into one unified IR; the IR layer is the structural hub — design model, verifier, readable IDs, and text format, with simulation, synthesis, and formal verification all starting from it; below that it splits into a simulation path (event-driven 4-state, VCD/FST output, a Rust co-simulation API) and a synthesis/implementation path (flip-flop, memory, and FSM inference, AIG logic optimisation, LUT/cell mapping, post-synthesis equivalence checking, with back-end targets for FPGA place-and-route and ASIC Liberty/LEF/DEF/STA, plus X-Ray/Apicula bitstreams), while formal verification is listed separately with bounded model checking, k-induction, and equivalence checking. The footer lists the cross-cutting support: IP integration, tooling (LSP, build cache, HTML schematic viewer), the C ABI, and WebAssembly.</figcaption>
</figure>

## Placement and routing: a Site for each Cell, a Pip path for each Net

<figure markdown>
  ![Placement legalisation plus annealing, and negotiated-congestion routing over Pips](../assets/figures/reticle/reticle-02-place-and-route.webp)
  <figcaption>On the left `place::place()` legalises each cell to the nearest kind-matching Site, then runs simulated annealing (swap / move / macro move) to minimise HPWL; on the right every Net in `route::route()` becomes a chain of Pips, with congestion removed by allowing overuse early and raising the cost of overused resources each round.</figcaption>
</figure>

Placement emits a Placement (Cell → Site); routing emits the set of Pips each Net uses. The constraint is visible in the picture too: a LUT can only sit in a Site with `kind = lut`.

In this implementation placement unfolds into four steps, from global planning down to local annealing.

<figure markdown>
  ![reticle placement: from global planning to local annealing](../assets/figures/reticle/reticle-30-placement-stages.webp)
  <figcaption>Four rows, four jobs: global placement solves the continuous optimisation analytically to get rough regions quickly and offers deterministic descent; simulated annealing moves cells at random, evaluates the cost change, and accepts worse solutions with some probability to escape local optima, with half-perimeter wirelength HPWL as the cost, converging from global exploration to a local optimum as the temperature falls; threshold accepting differs from probabilistic acceptance in that it only takes moves within a threshold deterministically, enabled by `--place-refine wander`, as a final touch-up before the last placement round; and timing-driven placement folds clock paths, clock skew, and multicycle constraints into the placement estimate so critical paths are optimised first. The bottom row is the execution order of those four steps.</figcaption>
</figure>

<figure markdown>
  ![reticle routing: negotiated congestion and rip-up](../assets/figures/reticle/reticle-31-routing-loop.webp)
  <figcaption>PathFinder-style negotiated congestion on top and A* searching concrete paths below, in a four-step loop: build the Steiner tree → A* path search → congestion cost update → rip-up and re-route, iterating until there are no conflicts. The left note explains negotiation: early iterations allow nets to overuse shared resources, and the cost of congested resources rises with each iteration, forcing later searches onto looser paths. The right note explains rip-up: when a net cannot be routed, or a critical net needs resources that are taken, unimportant nets are torn up so the critical one goes first, and the torn-up nets rejoin the queue with a retry cap that guarantees termination. Footnotes: the Steiner tree builds an approximately optimal shortest connection tree for multi-pin nets, and A* with Gridless mode supports gridless routing, generating torn-up routes from an occupancy map and spacing rules.</figcaption>
</figure>

## Four basic nouns: BEL / Tile / Pip / RTBS

<figure markdown>
  ![Definition cards for BEL, Tile, Pip, and RTBS](../assets/figures/reticle/reticle-03-four-nouns.webp)
  <figcaption>A BEL is the basic logic unit (`kind` is lut, ff, carry, io, gb, or bram) and one BEL declaration becomes one site on every tile of that type, such as `X3Y5/lc0_lut`; a Pip is a directed src-wire → dst-wire connection, and an empty `bits` means it is permanently on and needs no configuration at routing time.</figcaption>
</figure>

RTBS is the bitstream container: a 4-byte magic, compact and self-describing, one-to-one with `.asc`, and not a vendor configuration image. The four nouns divide the work — BEL decides what goes where, Tile decides where, Pip decides how things connect, RTBS decides how it is stored.

## From .arch text to the in-memory model

<figure markdown>
  ![`.arch` text declarations parsed into the Rust model in `src/fpga/device.rs`](../assets/figures/reticle/reticle-04-arch-to-memory.webp)
  <figcaption>A `.arch` file describes one device (e.g. `tile logic keyword logic_tile bits 118 40`); parsing yields the Rust model in `src/fpga/device.rs`: `Arch` as the top container, `TileType` as the blueprint, `BelRole` for roles, `PipDecl` for connections.</figcaption>
</figure>

The text declaration is what humans edit, the in-memory model is what the tools consume, and the two correspond one to one.

## Core types in device.rs

<figure markdown>
  ![Arch, TileType, BelRole, BramModeLayout, and WireDecl/PipDecl in `device.rs`](../assets/figures/reticle/reticle-05-device-rs-types.webp)
  <figcaption>`Arch` holds `parts`, `grid: (width, height)`, and `tile_types: Vec<TileType>`; a `TileType`'s `bit_rows / bit_cols` fix the size of that tile's bit image; `BelRole` is an enum that gives each BEL a semantic role (Lut, Mmcm, Bscan, Icap, and so on).</figcaption>
</figure>

The split is clean: TileType is the blueprint, BelRole supplies meaning, ConfigBit lands on a bit position. `WireDecl { name, dx, dy }` and `PipDecl { src, dst, bits }` cover geometry and switches.

## Text declarations map one-to-one onto memory types

<figure markdown>
  ![A table mapping `.arch` keywords to memory types](../assets/figures/reticle/reticle-06-arch-decl-to-type.webp)
  <figcaption>Every `.arch` keyword lands on a type: `device / arch` → `Arch`, `tile` → `TileType`, `wire` → `WireDecl`, `bel` → `BelDecl` (with kind and role), `pip` → `PipDecl`, and `config` / `tied` → `ConfigEntry`.</figcaption>
</figure>

Hence "a new device is a new .arch file": one declaration file is enough, the Rust types need no device-specific changes, and placement, routing, and the bitstream adapt automatically.

## Arch and TileType: a flat blueprint

<figure markdown>
  ![The field structure of Arch and TileType](../assets/figures/reticle/reticle-07-arch-tiletype-blueprint.webp)
  <figcaption>`.arch` is deliberately flat and members refer to each other by explicit tile type name. A `TileType` holds three kinds of member — `wires`, `bels`, `pips` — and a wire's `span` can cross tiles, as in `span 4 0` extending four tiles in the column direction.</figcaption>
</figure>

`asc_device` and `globals` also sit at the Arch level: they belong to the whole architecture rather than to any single tile.

## grid and parts inside Arch

<figure markdown>
  ![The Arch structure tree with grid and parts marked](../assets/figures/reticle/reticle-08-arch-grid-parts.webp)
  <figcaption>`grid` and `parts` are architecture-level metadata: they are not inside `TileType` and do not take part in BEL or Pip declarations; they only give tile_type instantiation a spatial frame and a device owner.</figcaption>
</figure>

In one line: `grid` says how large a grid the tiles are instantiated on, `parts` says which chips that grid applies to.

## grid: the size of the physical space

<figure markdown>
  ![A 14-column by 18-row tile grid, (0,0) top-left and (13,17) bottom-right](../assets/figures/reticle/reticle-09-grid.webp)
  <figcaption>`grid 14 18` means 14 columns by 18 rows, with `(0, 0)` at the top left and `(13, 17)` at the bottom right; it is just two numbers and carries no logic.</figcaption>
</figure>

`grid` only fixes how large the physical space is and which coordinates are legal; what sits at each position is decided by the tile type.

## parts: the list of applicable devices

<figure markdown>
  ![Several part declarations in one `.arch` sharing the same architecture description](../assets/figures/reticle/reticle-10-parts.webp)
  <figcaption>`parts: Vec<String>` takes one part number per line, such as `part "xc7a35t"` and `part "xc7a50t"`: the two share one fabric structure, meaning the same tile type set and grid size.</figcaption>
</figure>

`parts` decides which part numbers the architecture description covers, so it is a statement of applicability rather than of resources.

## grid and parts are metadata only

<figure markdown>
  ![Type, role, and resource relation for grid and parts](../assets/figures/reticle/reticle-11-grid-vs-parts.webp)
  <figcaption>The two play different roles: `grid: (u32, u32)` is the spatial boundary and fixes the coordinate range of tile_types instantiation; `parts: Vec<String>` is the device list, which does not affect resources but limits where the architecture applies.</figcaption>
</figure>

The key line is the last one: neither stores BELs or Pips; both merely provide a container and an index for the logic resources.

## The number of tile types comes from the database

<figure markdown>
  ![Tile type counts for three architecture descriptions](../assets/figures/reticle/reticle-12-tiletype-count.webp)
  <figcaption>`tile_types.len()` depends only on how many entries the file declares: a synthetic test architecture has exactly 1; the 7-series tilegrid has CLB, IO, BRAM, DSP, and CMT tiles; UltraScale+ adds logic, CAR, and clock tiles.</figcaption>
</figure>

That is why reticle has no built-in `enum TileType` and no fixed total — it only parses and reuses.

## A Tile is a spatial container

<figure markdown>
  ![Device → Tile → BEL / Wire / Pip containment](../assets/figures/reticle/reticle-13-tile-container.webp)
  <figcaption>BELs (lookup tables and flip-flops) and Pips (programmable switches) both belong to a Tile; they sit side by side and do not contain one another, meeting only through Wires (routing lines).</figcaption>
</figure>

This containment fixes the granularity of every "position" in the back end: placement puts a Cell into a BEL site inside a Tile, and routing wires between Tiles over Pips.

## TileType: declared once, reused everywhere

<figure markdown>
  ![Several tile instances sharing one TileType declaration](../assets/figures/reticle/reticle-14-tiletype-reuse.webp)
  <figcaption>The number of tile types is set by the architecture file, not by grid size: a 14×18 grid needs 3 declarations, not 252 copies. Each tile instance is identified by its tile type plus coordinates, e.g. `X3Y5/lc0_lut`.</figcaption>
</figure>

A `TileType`'s fields are the blueprint itself: `name`, `keyword`, `bit_rows / bit_cols`, `wires`, `bels`, `pips`.

## BEL and Pip are only indirectly related

<figure markdown>
  ![A signal leaving a BEL pin onto a Wire and stepping through Pips to another BEL](../assets/figures/reticle/reticle-15-bel-and-pip.webp)
  <figcaption>A BEL is a function point, a Pip is a switch, and a Wire is a conductor: BEL pins attach to Wires, Pips join two Wires, and the signal is switched segment by segment; BELs and Pips never nest.</figcaption>
</figure>

That is why the router only searches a graph of Pips yet still starts from BEL pins — both endpoints are BEL pins, and everything between them is Pips.

## The reference chain from Arch to ConfigBit

<figure markdown>
  ![The reference graph Arch → TileType → wires / bels / pips → ConfigBit](../assets/figures/reticle/reticle-16-reference-chain.webp)
  <figcaption>One chain links meaning to bits: a BEL's `pins` point at a `WireRef`, its `config` is a `Vec<ConfigEntry>` (`Cell(primitive, bits)` or `Tied(pin, value, bits)`), and a Pip's `bits: Vec<ConfigBit>` converges on the same atom.</figcaption>
</figure>

`ConfigBit` is the single atom shared by BEL configuration and Pip configuration. A new device therefore needs only a new `.arch` database, and the bitstream module stays untouched.

## Four stages share one database

<figure markdown>
  ![The device database consumed by placer, router, bitstream generator, and timing analyser](../assets/figures/reticle/reticle-17-four-consumers.webp)
  <figcaption>One body of device knowledge, each stage taking what it needs: the placer uses `BelRole` to decide whether a BEL can host a logic type (where to put it), the router builds its resource graph from `PipDecl` (how to connect), the bitstream generator collects `ConfigBit` (which bits to write), and the timing analyser picks a delay model per `BelRole` (how fast each arc is).</figcaption>
</figure>

`Arch` is the single source of device knowledge and all four stages only read it — which is what lets this back end keep device support and algorithms apart.

## ConfigBit: rendering configuration meaning as a coordinate

<figure markdown>
  ![Pip switches, the bits needed by LUT4 and DFF, and ConfigBit as one cell in a tile bitmap](../assets/figures/reticle/reticle-18-configbit-coord.webp)
  <figcaption>LUT4 and DFF occupy only the bits that must be set when the primitive is selected, and always-on connections need no configuration bit at all; `ConfigBit (row, col)` is ultimately a single cell of the tile bit image.</figcaption>
</figure>

The bitstream module writes bits by coordinate and never interprets them; all meaning lives in the architecture database.

## From configuration meaning to a bit position (with the RTBS header)

<figure markdown>
  ![ConfigEntry::Cell / Tied and PipDecl.bits reduced to ConfigBit, plus the RTBS layout](../assets/figures/reticle/reticle-19-configbit-to-bit.webp)
  <figcaption>Three semantic sources (`ConfigEntry::Cell`, `ConfigEntry::Tied`, `PipDecl.bits`) reduce to `ConfigBit (row, col)` inside a row-major, low-bit-first tile image; on the right is the RTBS layout — 4-byte magic, 1-byte format version, the device string, the tile count, then per tile its coordinates, keyword, bitmap rows and columns, and `rows × cols / 8` bytes of data.</figcaption>
</figure>

Everything is little-endian, and `.asc` and RTBS carry exactly the same bits — the two outputs differ only in their shell.

## Bitstream generation: writing the configuration bits

<figure markdown>
  ![Bitstream generation: collecting ConfigBits from the Placement and Pip sets, emitting .asc and RTBS](../assets/figures/reticle/reticle-20-bitstream.webp)
  <figcaption>The inputs are the Placement (Cell → Site, such as `INIT`) and each Net's Pip set; collection looks everything up in Arch — `BelDecl.ConfigEntry` supplies the bits a primitive on that BEL needs, `PipDecl.bits` the bits a Pip needs — and lays them out as a `bit_rows × bit_cols` image.</figcaption>
</figure>

Two output forms follow: IceStorm-style `.asc` text, and a binary container with a `magic: RTBS` header (little-endian, row-major, low-bit-first). The generator never needs to understand LUT or Pip semantics; it only writes `ConfigEntry` and `Pip.bits`.

## The front end: IR and toolchain

Everything above is the back end. These last two figures go back upstream: Verilog / VHDL is first parsed into one unified design IR, and synthesis, formal verification, timing analysis, and IP integration all start from it. They sit here not for ordering but so the back end reads first.

<figure markdown>
  ![The unified design IR: front-end production, the IR, back-end consumption](../assets/figures/reticle/reticle-21-frontend-ir.webp)
  <figcaption>On the left both front ends take the same road — the verilog and vhdl front ends each run "lexing → parsing → semantics → elaboration" and merge into the unified design IR in the middle. The IR is centred on `Design = an arena of Modules` (with an optional top), holding eight parallel node kinds: Net / NetId, Memory / MemoryId, Expr /, Instance / InstanceId, MetainfoId, ProcessId, Cell / CellId, each with its own typed values. On the right sit the consumers: sim, synth, formal, timing, fpga, viewer, cache. The footnotes make two points: mixed-language designs need no special handling (what you simulate is what I synthesise), and arena plus Copy-id makes cloning, serialising, and diff comparison cheap — the basis for incremental compilation.</figcaption>
</figure>

<figure markdown>
  ![Four tool faces: synthesis, formal, timing, and IP integration](../assets/figures/reticle/reticle-22-frontend-toolchain.webp)
  <figcaption>Four cards for the four tool faces built on that IR: synth in three steps (behavioural lowering rewrites processes and continuous assignments into a combinational network and lowers arithmetic units to gates; an optimization loop of Fsm inference → Merge → ConstFold → WReduce → FFopt → Dce produces an AIG; technology mapping takes the AIG to a LUT or primitive netlist, then a miter plus simulation verifies the mapping); formal uses an in-house CDCL SAT core with bit-blasting to CNF, bounded model checking with k-induction, and equivalence checking, with traces exported as VCD; timing has sta (arrival and required times, ClockSpec, TimingOptions, ClockMode) and cdc (walk back to the clock source, find domain crossings, decide whether they are protected by synchronisers); IP integration offers manifest, resolve (dependency graph and version choice, emitting `reticle.lock`), bus, interconnect, and the interface macro.</figcaption>
</figure>

## The whole flow: from netlist to timing closure

The earlier sections split the stages apart; this one joins all four into a single loop.

<figure markdown>
  ![The core flow: from netlist to timing closure](../assets/figures/reticle/reticle-27-core-flow.webp)
  <figcaption>The netlist goes into pack (fine-grained cells pushed into BELs), then place (annealing-style placement whose cost includes wirelength and timing), then route (the negotiated routing loop that rips up and re-routes while resources conflict), and finally into timing_closure; if closure is not met, timing feedback sends it back to placement and routing, closing the loop. All four stages share the same architecture data (the grid and TileTypes in `.arch`), so every step can compute real delay and occupancy.</figcaption>
</figure>

Drawn as a pipeline, the same loop shows what each stage produces.

<figure markdown>
  ![Sub-figure A: the overall pipeline](../assets/figures/reticle/reticle-29-pipeline.webp)
  <figcaption>The post-synthesis netlist (IR plus constraints) runs through three stages: (1) analytic placement → simulated annealing → threshold-accepting refinement, producing a coordinate $(x,y)$ for every cell; (2) the negotiated congestion loop (A* search plus rip-up and re-route), producing each net's resource path — the actual routing; (3) timing extraction and STA, computing every path's slack and identifying the critical paths. If slack is negative, timing feedback sends the design back to placement and routing for another pass, and only then are the bitstream and reports emitted.</figcaption>
</figure>

## The timing model: DelayModel and its three implementations

A timing graph only says who connects to whom; knowing how slow each edge is requires weights on the edges, and those weights come from the timing model.

<figure markdown>
  ![Where the timing model sits in the reticle flow](../assets/figures/reticle/reticle-23-timing-model-position.webp)
  <figcaption>Starting from the post-synthesis netlist: build the timing graph (nodes are pins, edges are cell arcs and net arcs) — at this point the edges carry connectivity only, no delay numbers; query DelayModel for each arc to get rising/falling × max/min plus slew, producing a weighted timing graph; STA then propagates arrival times forward and required times backward to obtain slack and $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$, $f_{\max}=1/T_{\min}$. Footnote: without a timing model the graph only says who connects to whom, and neither delay nor frequency can be produced.</figcaption>
</figure>

<figure markdown>
  ![The DelayModel interface answers only four questions](../assets/figures/reticle/reticle-24-delaymodel-interface.webp)
  <figcaption>The interface is deliberately narrow: cell_arc (cell type, input pin, output pin, input slew, output load → rising/falling max, min, slew), net_arc (net and load → max_delay, min_delay), pin_capacitance (capacitance that affects the driver's delay), and constraint (flip-flop → setup, hold). The model does not know the graph topology, it is only queried; traversal belongs to STA, numbers belong to the model. The footnote: UnitModel, LibertyModel, and FpgaModel all implement these four queries.</figcaption>
</figure>

<figure markdown>
  ![The delay parameters each arc carries](../assets/figures/reticle/reticle-25-arc-delay-params.webp)
  <figcaption>One cell arc's return value splits into two columns: rising max_delay 0.313 ns, min_delay 0.201 ns, slew 0.045 ns; falling 0.297 ns, 0.188 ns, 0.041 ns. The lower half shows chained propagation — cell A's output slew becomes cell B's input slew, so delay → slew → next delay forms a chain of dependencies. The footnote explains the split into max/min (setup walks the slowest path, hold the fastest) and into rising/falling (pull-up and pull-down may not be symmetric, so single-edge modelling misses violations).</figcaption>
</figure>

<figure markdown>
  ![Three implementations and their accuracy tiers](../assets/figures/reticle/reticle-26-three-models.webp)
  <figcaption>One interface, three implementations: UnitModel sets cell arc delay to 1 and net arc delay to 0 — hand-checkable but not the real device, used for unit tests or when no process library exists; LibertyModel reads the `.lib` two-dimensional table (axes are input transition time and output load) and bilinearly interpolates delay and output slew, the ASIC path; FpgaModel indexes by primitive (SB_LUT4, TRELLIS_FF, MUXF7/MUXF8, BRAM) and falls back to UnitModel for primitives outside the table, where the numbers in placeholders are placeholders, not characterisation data. The lower you go, the closer to real silicon and the more it depends on process data.</figcaption>
</figure>

## Notes

The figures were made by the reticle project's author and are used here as published; the labels inside them are in Chinese, and the English and Chinese pages share the same images. The original colouring, including the dark-themed slides, is left untouched. To see the performance consequences of these structures, go back to [4.3 Why FPGA Routing Is Slow](routing-slow.md).

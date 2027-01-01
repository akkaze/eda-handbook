---
title: "nextpnr: the bitstream and the three stages"
description: "A bitstream translates configuration meaning into bit coordinates: .asc and .bin carry the same bits, a ConfigBit is one cell of the tile bitmap, and pack, place and route each own a stage."
---

# nextpnr: the bitstream and the three stages

The bitstream and the three stages are two sides of one thing: the file holds bits, the tool walks pack, place and route.

## What actually goes into a bitstream

`.asc` is text and `.bin` is the packed binary, and both carry exactly the same configuration bits. A third container makes the point clearly: generating a bitstream is nothing but translating "configuration meaning" into "bit coordinates".

<figure markdown>
  ![Pip switches, the bits needed by LUT4 and DFF, and ConfigBit as one cell in a tile bitmap](../../assets/figures/reticle/reticle-18-configbit-coord.webp)
  <figcaption markdown="1">LUT4 and DFF occupy only the bits that must be set when the primitive is selected, and always-on connections need no configuration bit at all; `ConfigBit (row, col)` is ultimately a single cell of the tile bit image.</figcaption>
</figure>

The bitstream module writes bits by coordinate and never interprets them; all meaning lives in the architecture database.

<figure markdown>
  ![ConfigEntry::Cell / Tied and PipDecl.bits reduced to ConfigBit, plus the RTBS layout](../../assets/figures/reticle/reticle-19-configbit-to-bit.webp)
  <figcaption markdown="1">Three semantic sources (`ConfigEntry::Cell`, `ConfigEntry::Tied`, `PipDecl.bits`) reduce to `ConfigBit (row, col)` inside a row-major, low-bit-first tile image; on the right is the RTBS layout — 4-byte magic, 1-byte format version, the device string, the tile count, then per tile its coordinates, keyword, bitmap rows and columns, and `rows × cols / 8` bytes of data.</figcaption>
</figure>

<figure markdown>
  ![Bitstream generation: collecting ConfigBits from the Placement and Pip sets, emitting .asc and RTBS](../../assets/figures/reticle/reticle-20-bitstream.webp)
  <figcaption markdown="1">The inputs are the Placement (Cell → Site, such as `INIT`) and each Net's Pip set; collection looks everything up in Arch — `BelDecl.ConfigEntry` supplies the bits a primitive on that BEL needs, `PipDecl.bits` the bits a Pip needs — and lays them out as a `bit_rows × bit_cols` image.</figcaption>
</figure>

Two output forms follow: IceStorm-style `.asc` text, and a binary container with a `magic: RTBS` header (little-endian, row-major, low-bit-first). The generator never needs to understand LUT or Pip semantics; it only writes `ConfigEntry` and `Pip.bits` — which is what `icepack` in step 3 does too, except that it faces a known device format.

## The three internal stages: pack, place, route

The nextpnr log is staged, and each stage corresponds to a concept from the previous chapter:

| Stage | What it does | What the log shows |
| --- | --- | --- |
| pack | Merges LUTs, FFs, and carry chains into device primitives (logic cells, IO cells, BRAM) | `Packing ...` lines, ending with a `Packed logic cells` style count |
| place | Decides which array site each cell occupies; simulated annealing plus timing drive | `Placing N cells`, then annealing progress and a legality check |
| route | Finds a path through the programmable interconnect for every net | `Routing ... arcs`, `Routing complete`, or an unrouted-net count on failure |

Placement is a global optimization problem: shorter connections between cells mean less interconnect delay. nextpnr uses simulated annealing by default, perturbing the placement, evaluating the cost — wirelength and timing together — and accepting or rejecting, until the cost stops improving. `--placer` selects another algorithm, but the legal values differ per arch plugin, so check `nextpnr-ice40 --help`.

Routing is closer to graph search: build a capacity-annotated graph of interconnect resources and search a path for each net. iCE40 ships two routers; `--router router2` is a different algorithm that sometimes does better on congested designs, at the cost of runtime.

In nextpnr that graph lives in two places: flat POD tables on the architecture side, per-pip availability checks on the search side.

<figure markdown>
  ![Bel / Pip / Wire encoding and router1's conflict handling](../../assets/figures/nextpnr/nextpnr-03-bel-pip-wire.webp)
  <figcaption markdown="1">A logical port lands on a tile wire through `wires[]`, pips form the directed interconnect, and conflict decisions belong to the architecture code.</figcaption>
</figure>

- Architecture side (chipdb): `BelInfoPOD` holds `name` / `type` / `bel_bucket` / `ports[]` / `wires[]` / `site` / `category`; `PipInfoPOD` holds `src_index` / `dst_index` / `site` / `bel` / `pseudo_cell_wires`; `TileWireInfoPOD` holds `pips_uphill` / `pips_downhill` / `bel_pins`.
- Logic to physics: BEL port `p` reaches tile wire `i` through `wires[p]`; a pip is a directed connection (`src=i, dst=j`) and `bel_pins` is the reverse index.
- Search side (router1): A\* wavefront expansion, where every candidate pip must pass `checkPipAvail(pip)`; `switches_locked[switch_index]` handles several nets contending for the same configuration bit.
- Conflict rules are defined entirely by architecture code (`FLAG_ROUTETHRU`, `bel_carry` constraints); when a pip is unavailable the router calls `getConflictingPipNet(pip) → ripup_net`, so the core never hard-codes physical conflict logic.

<figure markdown>
  ![The FPGA flow](../../assets/figures/fig-flow-fpga.svg)
  <figcaption markdown="1">After one run you can map the log back onto this figure: every Info section you saw is one box.</figcaption>
</figure>

Packing decides how hard the later routing will be, so it is worth two more figures.

<figure markdown>
  ![Packing density: a local property of the packing stage](../../assets/figures/fpga-pack/fpga-pack-01-density.webp)
  <figcaption markdown="1">Where packing sits, what it emits, how density is defined, and the pin bottleneck.

  - Packing happens after synthesis and before placement: LUTs, FFs, carry chains, and MUXes are pushed into basic physical resources (BELs) such as SLICEs, IO, EBR, and DSP, and the output is which logic cells sit in which BEL; placement then decides coordinates.
  - Density is $\rho(R)=\text{occupied BELs}\div\text{total BELs in region }R$, and can be computed per resource as $\rho_{\text{LUT}}$, $\rho_{\text{FF}}$, $\rho_{\text{pin}}$.
  - The footnote is the point: $\rho_{\text{pin}}$ often becomes the bottleneck before $\rho_{\text{LUT}}$ — logic can be packed very full, but the physical pins that leave the site are limited.
  </figcaption>
</figure>

<figure markdown>
  ![The pin bottleneck: why packing density affects routing](../../assets/figures/fpga-pack/fpga-pack-02-pin-bottleneck.webp)
  <figcaption markdown="1">One ECP5 SLICE (numbers illustrative) showing how pin density becomes a hot spot.

  - At low density $\rho=0.25$ a single LUT exits through F0 while the other pins idle, leaving routing loose.
  - At $\rho=1.0$ all four output pins are taken and four nets must leave the same SLICE.
  - Then $\text{pin\_density}(R)=\text{nets leaving }R\div\text{pin\_capacity}(R)$ rises, many nets pour out of one small region, demand over capacity spikes, and it becomes a congestion hot spot.
  </figcaption>
</figure>

The next two figures show why more density is not always better, and how much one netlist can differ between two packings.

<figure markdown>
  ![The two faces of packing density: too sparse and too dense both hurt](../../assets/figures/fpga-pack/fpga-pack-03-density-tradeoff.webp)
  <figcaption markdown="1">Three density bands, plus the packing objective that binds area, wirelength, and congestion.

  - Too low ($\rho\approx0.2$) wastes resources, scatters cells, lengthens nets, raises HPWL and the search space, and pushes delay up.
  - Moderate ($\rho\approx0.6-0.8$) balances utilisation against pin pressure, keeps wirelength sane and local congestion controllable, so routing needs fewer negotiation rounds and converges smoothly.
  - Too high ($\rho\approx1.0$) makes pins the bottleneck, concentrates $over(n)$ in a few regions, multiplies negotiation rounds and rip-ups, and degrades timing.
  - The packing objective at the bottom constrains area, wirelength, and congestion at once: $\min\ \lambda_{\text{area}}\cdot\text{used BEL}+\lambda_{\text{wire}}\cdot\text{HPWL}+\lambda_{\text{cong}}\cdot\sum\text{pin\_density}(R)$.
  </figcaption>
</figure>

<figure markdown>
  ![The same netlist, two packings](../../assets/figures/fpga-pack/fpga-pack-04-two-packings.webp)
  <figcaption markdown="1">Four LUTs whose outputs must all leave the SLICE: packing A puts all four into SLICE0, squeezing four outputs onto F0–F3, so the exit channel has demand=4 against capacity=2, $over=2$, and the four wires are forced to scatter and detour; packing B splits them across two SLICEs, each needing two exits, so demand=2, capacity=2, $over=0$. Same four LUTs, same nets, and packing B is far easier to route.</figcaption>
</figure>

## Next

Next, reading the output: how to read a timing report, how to look at a placement, and how all of it compares with ASIC — [4.2.3 Reading the output, and the ASIC comparison](03-reading.md).

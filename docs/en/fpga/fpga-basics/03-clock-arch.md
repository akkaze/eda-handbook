---
title: "Clock networks and device description"
description: "Why the clock cannot use the general routing, what BUFG and the global network solve, and the .arch-to-memory-model chain that turns a part into a database tools can read."
---

# Clock networks and device description

The first two pages were about logic; this one is about two resources you cannot move freely: the clock network, and the architecture database that describes the whole part.

## Clock networks and BUFG

An FPGA clock does not travel on ordinary routing, and this is where it differs most from an ASIC clock tree.

<figure markdown>
  ![Why a BUFG is inserted](../../assets/figures/fpga-clock/fpga-clock-06-why-bufg.webp)
  <figcaption markdown="1">One clock source, two ways to connect it: without a BUFG the four branches each run on their own fabric wire, giving large skew and long delay; with a BUFG they run on the global clock network, which is physically symmetric, so skew is small.</figcaption>
</figure>

- The rules below are practical: insert a BUFG (global clock buffer, which puts a clock onto the dedicated low-skew network) when fanout (the number of input pins a signal drives) exceeds 8, force one when the target is an MMCM (mixed-mode clock manager, the on-chip block that multiplies and phase-shifts clocks)/PLL input, and do not insert one on the MMCM feedback path (CLKFBOUT to CLKFBIN) — keep it direct.

<figure markdown>
  ![BUFG: the global clock buffer](../../assets/figures/fpga-clock/fpga-clock-07-bufg.webp)
  <figcaption markdown="1">A BUFG feeds the clock into the global clock network laid out at manufacture and fans it out to hundreds of flip-flops.</figcaption>
</figure>

- Against an ordinary buffer it uses dedicated global wiring and is physically symmetric, so skew is guaranteed by device structure rather than computed in software; the price is scarcity (about 32 in a 7-series device, for example), and once they are gone no more can be allocated.

<figure markdown>
  ![A buffer and a BUFG side by side](../../assets/figures/fpga-clock/fpga-clock-08-buffer-vs-bufg.webp)
  <figcaption markdown="1">Six rows separate them</figcaption>
</figure>

- a plain gate circuit that can sit anywhere versus a hard resource at fixed positions; any signal (data, address, reset) versus clocks only; ordinary fabric wiring versus a dedicated symmetric network; skew that follows path length versus skew guaranteed by hardware; unlimited versus limited (32, for example); and the typical use — raising fanout and drive versus fanout above 8 or an MMCM/PLL input.

- A BUFG trades quantity and flexibility for low skew across the whole device.

<figure markdown>
  ![Costs and limits](../../assets/figures/fpga-clock/fpga-clock-09-cost-limits.webp)
  <figcaption markdown="1">More buffers is not better</figcaption>
</figure>

- each inserted stage adds its own delay, so over-inserting slows the path
- BUFGs are finite and cannot be reallocated once used; and different buffer instances carry process variation that STA must account for from real propagation delay.

- The two checklists below give the cases to insert (fanout above 8, an MMCM/PLL input, a clock that must cover a large area) and the cases not to (the MMCM feedback path, small fanout on a short path, ordinary data signals).

## How a device gets described: from .arch to the in-memory model

So far the FPGA has been taken apart into tiles, BELs, and Pips. A toolchain needs the same thing in machine-readable form: a description of the device. In implementations such as reticle that is a text `.arch` (architecture description) file, parsed into a Rust in-memory model.

<figure markdown>
  ![`.arch` text declarations parsed into the Rust model in `src/fpga/device.rs`](../../assets/figures/reticle/reticle-04-arch-to-memory.webp)
  <figcaption markdown="1">A `.arch` file describes one device (e.g.</figcaption>
</figure>

- `tile logic keyword logic_tile bits 118 40`); parsing yields the Rust model in `src/fpga/device.rs`: `Arch` as the top container, `TileType` as the blueprint, `BelRole` for roles, `PipDecl` for connections.

The text declaration is what humans edit, the in-memory model is what the tools consume, and the two correspond one to one.

Two more fields sit at architecture level and belong to no single tile: they only say how large a grid the description covers and which part numbers it applies to.

<figure markdown>
  ![The Arch structure tree with grid and parts marked](../../assets/figures/reticle/reticle-08-arch-grid-parts.webp)
  <figcaption markdown="1">`grid` and `parts` are architecture-level metadata: they are not inside `TileType` and do not take part in BEL or Pip declarations; they only give tile_type instantiation a spatial frame and a device owner.</figcaption>
</figure>

<figure markdown>
  ![A 14-column by 18-row tile grid, (0,0) top-left and (13,17) bottom-right](../../assets/figures/reticle/reticle-09-grid.webp)
  <figcaption markdown="1">`grid 14 18` means 14 columns by 18 rows, with `(0, 0)` at the top left and `(13, 17)` at the bottom right; it is just two numbers and carries no logic.</figcaption>
</figure>

<figure markdown>
  ![Several part declarations in one `.arch` sharing the same architecture description](../../assets/figures/reticle/reticle-10-parts.webp)
  <figcaption markdown="1">`parts: Vec<String>` takes one part number per line, such as `part "xc7a35t"` and `part "xc7a50t"`: the two share one fabric structure, meaning the same tile type set and grid size.</figcaption>
</figure>

Their division of labour reads well side by side:

<figure markdown>
  ![Type, role, and resource relation for grid and parts](../../assets/figures/reticle/reticle-11-grid-vs-parts.webp)
  <figcaption markdown="1">The two play different roles</figcaption>
</figure>

- `grid: (u32, u32)` is the spatial boundary and fixes the coordinate range of tile_types instantiation
- `parts: Vec<String>` is the device list, which does not affect resources but limits where the architecture applies.

The key line is the last one: neither stores BELs or Pips; both merely provide a container and an index for the logic resources. So "switching to another device" is just switching a `.arch` file — placement, routing, and bitstream generation need no device-specific changes.

## Next

That is the theory. [4.2 A full pass with nextpnr](../nextpnr/01-nextpnr.md) walks this chain on the command line: from a JSON netlist to an `.asc`, and then to a `.bin` you can load onto a board.

---
title: "Concepts: physical implementation"
description: "The physical-implementation entries: floorplan and utilization, HPWL, legalization, track/via/layer stack, congestion, CTS and skew, PDN and IR drop, and the antenna effect."
---

# Concepts: physical implementation

Every entry in this group belongs to turning a netlist into geometry, roughly in the order floorplan, placement, legalization, CTS, routing; each still follows what it is, the formula, a figure, and where it bites.

One and the same layout gets discussed at four scales: partitioning, the GCell (global routing cell, the unit of the global-routing grid) grid, the layer cross-section, and the DRV (design rule violation) feedback that closes the loop.

<figure markdown>
  ![The four scales of a chip's physical structure](../assets/figures/concepts/phys-01-four-scales.webp)
  <figcaption markdown="1">Four scales of one layout; a DRV is detected on the real geometry.</figcaption>
</figure>

- **Chip partitioning**: a tile is the smallest unit of parallel scheduling, and a die is several tiles side by side.
- **GCell grid**: nodes are grid points and edges are permitted routing directions; DRVs (shorts and spacing violations) are detected at this granularity.
- **Layer cross-section**: M3 / M5 run vertically, M4 / M6 horizontally, vias change layers, and the cell and pin layer sits at the bottom.
- **DRV feedback**: route → verify → DRV markers → next iteration, where the marker count picks the next round's strategy.

## Physical implementation

### Floorplan and utilization

**What it is**: fixing the die (chip boundary) and the core (area available for cells), placing IO pins and large macros (SRAM, PLL), and building the first version of the power grid. Utilization is total cell area over core area, i.e. $\mathrm{utilization} = \sum A_{cell} / A_{core}$.

**Formula**:

$$
\mathrm{utilization} = \frac{\sum A_{cell}}{A_{core}}
$$

**Where it bites**: high utilization is not a virtue. Above roughly 85% routing usually fails because wires need room to pass.

### HPWL (half-perimeter wirelength)

**What it is**: the standard wirelength estimate — box all pins of a net and take half the perimeter. It needs no real routing, which is why placement uses it as its objective.

**Formula**:

$$
\mathrm{HPWL}(e) = \big(\max_i x_i - \min_i x_i\big) + \big(\max_i y_i - \min_i y_i\big)
$$

<figure markdown>
  ![HPWL bounding box](../assets/figures/fig-hpwl.svg)
  <figcaption markdown="1">Five cells boxed by their net; width plus height is that net's HPWL.</figcaption>
</figure>

**Where it bites**: HPWL is good for small nets, optimistic for large ones, and blind to congestion — which is why placement adds density and congestion penalties.

### Legalization

**What it is**: analytical placement produces continuous coordinates that may overlap and may not lie on rows. Legalization snaps cells to the nearest legal position (site-aligned, inside a row, no overlap) while moving them as little as possible.

**Formula** (minimum displacement):

$$
\min \sum_i \big\| p_i - p_i^{legal} \big\|_1
\quad \text{s.t. no overlap, site-aligned}
$$

**Where it bites**: legalization always worsens HPWL. If placement ignored density, legalization will overcrowd a local region.

### Track, via, layer stack

**What it is**: routing resources form a layered grid. Each layer has a fixed pitch and legal center lines called tracks; layers connect through vias; adjacent layers usually alternate direction to limit crosstalk.

**Formula** (tracks available on one layer):

$$
N_{track} = \left\lfloor \frac{W_{core}}{\mathrm{pitch}} \right\rfloor
$$

**Where it bites**: pin density causes more routing failures than cell density — the number of pins a cell demands is bounded by local track count.

### Congestion

**What it is**: places where demand (nets that want to cross) exceeds supply (available tracks). Global routing measures overflow per gcell; detailed routing is where it actually hurts.

**Formula**:

$$
\mathrm{overflow} = \max\big(0,\; \mathrm{demand} - \mathrm{capacity}\big)
$$

<figure markdown>
  ![Routing flow](../assets/figures/fig-routing.svg)
  <figcaption markdown="1">Global routing decides roughly where a net goes; detailed routing commits to tracks and vias.</figcaption>
</figure>

**Where it bites**: local congestion is usually a placement problem. Go back and add density penalty instead of grinding inside the router.

### CTS, skew, and latency

**What it is**: the clock must reach every flip-flop, ideally at the same moment. CTS (clock tree synthesis) inserts buffers to build a clock tree; skew is the spread between earliest and latest arrival, latency is the total delay from source to leaf.

**Formula**:

$$
\mathrm{skew} = \max_i t_i - \min_i t_i, \qquad
\mathrm{latency} = \max_i t_i
$$

(Some tools report latency as the average source-to-leaf delay; check which convention a report uses.)

<figure markdown>
  ![Clock tree](../assets/figures/fig-clock-tree.svg)
  <figcaption markdown="1">Three buffer levels fan the clock to three leaves; unequal depth produces skew by construction.</figcaption>
</figure>

**Where it bites**: after CTS every timing number must be recomputed, because the clock is no longer ideal. Pre-CTS slack is a reference, not a verdict.

### PDN and IR drop

**What it is**: the power delivery network is a grid of metal stripes and vias. Current through metal and via resistance drops voltage, so cells see less than nominal VDD and run slower.

**Formula**:

$$
V_{cell} = V_{DD} - I \cdot R_{pdn}, \qquad
P_{dyn} = \alpha \, C \, V_{DD}^2 \, f
$$

**Where it bites**: IR drop is **local**. An acceptable average says nothing about individual cells; hotspots cluster near macros and in the die center.

### Antenna effect

**What it is**: during plasma etch, long metal lines collect charge. If the line connects only to a gate, there is no discharge path and the gate oxide can be damaged. The check compares metal area to gate area.

**Formula**:

$$
\mathrm{antenna\ ratio} = \frac{A_{metal}}{A_{gate}} \le \mathrm{limit}
$$

**Where it bites**: two fixes exist — jump the long wire to a higher layer (breaking the accumulation), or insert a reverse diode. Layer jumps add vias and can create new DRC violations.

## One question, five answers

Everything on this page comes back to one question: how do logical objects land on physical resources, and how do algorithms read physical constraints. Five open-source projects answer it differently, and the difference comes down to two things — **where** the physical constraint is encoded and **when** it is read.

<figure markdown>
  ![Five paradigms of physical mapping](../assets/figures/concepts/phys-02-five-paradigms.webp)
  <figcaption markdown="1">One question, five answers; the difference is where the constraint is encoded and when it is read.</figcaption>
</figure>

- **nextpnr**: the rules are delegated to architecture code. The physical structure is flat POD (plain old data) tables (indexed `Bel` / `Pip` / `Wire`), the mapping runs from a BEL port through `wires[]` to a tile wire, and the search calls `checkPipAvail` per pip.
- **TritonRoute**: the rules become grid cost. The physical structure is a 3D grid plus GCell boundary pins, and edge cost is $\text{base} + \text{DRC} + \text{Shape} + \text{Marker}$.
- **OpenDB**: the physical presence is modelled as a queryable library. Paged-table objects plus `dbBox` / `dbSBox` primitives, with the mapping running from `dbMTerm` / `dbMPin` to `dbITerm` (the instance).
- **OpenSTA** (an open-source static timing analyser): physical detail is deliberately stripped. Vertex and Edge carry no geometry; `vertexIndex` maps a pin to a vertex, and delay only reads Liberty and SPEF (standard parasitic exchange format, the parasitic RC file).
- **TritonCTS**: materialization is postponed until after construction. The logical clock tree is written to `dbInst` / `dbNet` in one go, construction only checks legality, and balancing happens afterwards.

## Next

The last group is verification plus the quick references: DRC, LVS, RCX and SPEF, the two halves of power, file formats and units — [6.1.3 Verification, formats, and units](03-verify.md).

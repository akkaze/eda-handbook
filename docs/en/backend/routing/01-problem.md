---
title: "Routing: the problem, the layers, the capacity"
description: "Why routing is a hard combinatorial problem: the global/detailed split, track, pitch and via vocabulary, the four families of design rules, and where gcell capacity comes from."
---

# Routing: the problem, the layers, the capacity

Everything before this point was still "logical" arrangement: cells have sizes and coordinates, the clock has a tree. Routing is the first step that turns connections into geometry — each net becomes a chain of metal segments and vias, and none of them may touch a neighbour, break a spacing rule, or punch through a gate oxide.

It is also the most classical algorithmic problem in the back end: given a layer stack, a rule set, and two endpoints, find a legal path.


## Definition, and why it is hard

**The routing problem**: under a given metal stack and design rule set, find for every net a connected geometric path that satisfies width, spacing, via, and area rules, with no two nets shorted together.

Two things make it hard. First, it is combinatorial — once path selection is formalised, deciding whether a legal routing exists is NP-complete. Second, it is huge: a mid-size design has hundreds of thousands of nets and tens of millions of graph elements, and the rules vary by layer and direction. Production tools therefore always decompose and iterate rather than solve once.

## Global and detailed: splitting the problem in two

<figure markdown>
  ![The four stages of routing](../../assets/figures/fig-routing.svg)
  <figcaption markdown="1">From pins, global routing first allocates channels on the coarse gcell grid, detailed routing then fixes exact geometry and vias on tracks, and finally DRC and antenna checks run.</figcaption>
</figure>

- The red loop is rip-up and reroute: violating nets are torn out and redone until convergence.

- **Global routing**: dice the core into gcells (grid cells: the coarse tiles in which capacity and congestion are counted) and decide only which gcells each net crosses and through which edge. Exact coordinates are unknown, but usage and capacity per cell can be computed (the tracks already taken versus the tracks the cell can hold), which is what makes congestion control possible. This step decides whether detailed routing has a solution at all.
- **Detailed routing**: place concrete coordinates on each layer's track grid, handling spacing, vias, inter-layer alignment, and every DRC rule. This is the step that actually draws metal.

$$\mathrm{usage}(g)\le \mathrm{capacity}(g)\quad \forall g \in \text{gcells}$$

Global routing satisfies this as far as it can; cells it cannot satisfy are overflow (demand above capacity, where detailed routing is likely to fail), reported as hotspots.

Routing really runs five steps, and global and detailed are only two adjacent ones.

<figure markdown>
  ![The five steps of routing](../../assets/figures/routing/route-steps-01-five-steps.webp)
  <figcaption markdown="1">Five steps</figcaption>
</figure>

- preparation (read the DEF, the design exchange format that records cell positions and routing geometry, plus process files and timing constraints; build the grid and resource graph) → global routing (plan the rough path on the grid) → detailed routing (assign concrete tracks and vias) → spacing and short repair (local detours or layer changes) → post-route optimization (compress wirelength, fix timing).

- The line underneath is the point: adjacent steps loop back into each other, so this is not a one-way pipeline.

<figure markdown>
  ![Global routing: planning the path on a grid](../../assets/figures/routing/route-steps-02-global.webp)
  <figcaption markdown="1">Global routing cuts the die into G-cell tiles and decides only which tiles each net roughly passes through and how much capacity it consumes per tile — no actual metal is drawn.</figcaption>
</figure>

- Capacity and congestion are what it cares about: each net is annotated with used over total capacity, and an over-capacity tile is a warning that detailed routing will fail there later.

<figure markdown>
  ![Detailed routing: turning paths into real metal](../../assets/figures/routing/route-steps-03-detailed.webp)
  <figcaption markdown="1">Detailed routing turns the global path into real geometry: assign segments to specific tracks, insert vias where layers change, and connect the wire to the standard-cell pins.</figcaption>
</figure>

- This step must obey every layer's design rules, which is why a route that "looked available" in global routing can be impossible here.

<figure markdown>
  ![Post-route checks: spacing violations and repair](../../assets/figures/routing/route-steps-04-post-check.webp)
  <figcaption markdown="1">After routing, check item by item: spacing violations (two wires too close), shorts (different nets joined), and opens (a connection that should exist and does not).</figcaption>
</figure>

- Repair means local detours or layer changes, and each change forces a re-check of the affected region — which is why routing rarely converges in one pass.

## Vocabulary

| Term | Meaning |
| --- | --- |
| track | an equally spaced routing channel on a metal layer; wires live on tracks |
| pitch | distance between adjacent tracks (wire width plus minimum spacing) |
| via | a cut connecting two adjacent layers; any layer change needs one |
| preferred direction | the preferred routing direction of a layer, typically met1 horizontal, met2 vertical, alternating |
| NDR | non-default rule: wider wire or double spacing for special nets (clock, differential) |
| antenna | charge accumulated on long metal during etch, which can break gate oxide |
| crosstalk | interference through coupling capacitance between adjacent wires |
| DRC / DRV | design rule violations: the former geometric, the latter also covering timing-side limits |

The alternating-direction convention matters: adjacent layers are naturally orthogonal, which reduces parallel-run crosstalk and makes "change layer = turn" the router's basic move.

A net is the protagonist of the whole routing problem, so its accounting is worth pinning down first.

<figure markdown>
  ![What a net is](../../assets/figures/routing/net-01-definition.webp)
  <figcaption markdown="1">A net is the electrical connection shared by one driver and all of its loads.</figcaption>
</figure>

- In the example, A drives B and C, which counts as one net (net1, $\text{fanout}=2$)
- D drives a flip-flop, another net (net2); the segment crossing a module boundary is net3.
- The footnote states the convention: nets are counted from connection relationships, not pin counts, so several loads on one signal remain one net.

<figure markdown>
  ![How many nets, counted by fanout](../../assets/figures/routing/net-02-count.webp)
  <figcaption markdown="1">Nets are counted as $\text{N\_net}=\text{total pins}-\text{repeated driver count}$; the example has 4 pins and 3 connection relationships, hence 3 nets.</figcaption>
</figure>

- The fanout histogram on the right (values illustrative, not measured) shows that most nets drive only one or two loads and the average fanout is small, while the few high-fanout nets are exactly the ones that need Steiner trees (a shortest connection tree that may add branch points beyond the pins) and negotiated congestion to allocate resources.

<figure markdown>
  ![The routing region: layers, tracks, and vias](../../assets/figures/routing/route-layers-01-track-via.webp)
  <figcaption markdown="1">Routing happens in a stack of metal layers.</figcaption>
</figure>

- The preferred direction alternates between adjacent layers (horizontal, vertical).
- Every wire must sit on a track in its own layer, and changing layers requires a via.
- Standard cells occupy the bottom area, leaving only the routing channels above them.

- Upper layers have wider wires and lower resistance, which suits long-distance and global nets, but a via is itself a source of resistance and yield risk.

## How fine a rule really is

Design rules are far more than "wires may not be close". A router handles at least four families:

- **Width**: minimum width per layer, plus recommended widths for special nets (clock, power);
- **Spacing**: minimum distance between two wires on the same layer, usually growing with wire width;
- **Notch and end-of-line**: small notches in one shape and wire-end-to-wire-end distances each have their own thresholds;
- **Via rules (enclosure and cut spacing)**: metal must extend a margin around a via, and vias need spacing from each other.

These rules are tabulated in the layered definitions of the tech LEF (library exchange format: the abstract description of the process and the cells, including per-layer rules and obstructions). Every segment laid down is checked against those tables, which is why detailed routing is two to three orders of magnitude slower than global routing.

## The arithmetic of capacity

A gcell's routing capacity is not arbitrary; it follows from how many tracks the cell holds and how many of them may carry signal:

$$\mathrm{capacity}(g)\approx\sum_{l\in \text{layers}} \mathrm{usable\_tracks}(g,l)$$

"Usable" excludes what the power grid (PDN, power distribution network: the metal grid that delivers supply), macro obstructions (OBS, obstruction: areas inside a macro where no routing is allowed), and existing wires have taken. The thicker the PDN, the less capacity for signal — one more reason the PDN is fixed at floorplan time.

## The physical structure a real router sees

Capacity, gcell, DRV — none of these are abstract words. In TritonRoute they map one-to-one onto three things in the layout: the chip partitioning, the GCell grid, and the layer cross-section.

<figure markdown>
  ![The physical structure TritonRoute works on](../../assets/figures/routing/tritonroute-01-physical.webp)
  <figcaption markdown="1">From chip partitioning to the GCell grid to the layer cross-section: a DRV is a real short or spacing violation on the layout.</figcaption>
</figure>

- **Partitioning and tiles**: `FlexDR` hands one tile to one `FlexDRWorker`; inside a tile sit the standard-cell rows, outside runs the IO ring.
- **GCell grid**: the worker treats 2×2 GCells on its tile as one cubic search unit (a `FlexGridGraph` node) and drops to 1×1 for stubborn violations, at the price of being slower.
- **Layer cross-section**: M1 / M2 run horizontally, M3 / M6 vertically, vias join adjacent layers; upper layers suit long runs, lower layers reach the cell pins, and M6 often carries global nets such as reset.
- **Where DRVs come from**: spacing and shorts on the same layer, plus violations at vias. Markers land on the real layout, and their count and type feed back to `FlexDRFlow` to pick the next round's strategy.

## Next

The next page walks the search itself: the algorithm family, why a global pass can still fail in detailed routing, the antenna rule, and one OpenROAD command line — [3.4.2 Algorithms and a first pass](02-algorithms.md).

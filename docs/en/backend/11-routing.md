---
title: Routing
description: Turning every net into metal under the layer stack and design rules: gcell allocation in global routing, tracks and vias in detailed routing, PathFinder-style rip-up and reroute, and how antenna violations are fixed.
---

# Routing

Everything before this point was still "logical" arrangement: cells have sizes and coordinates, the clock has a tree. Routing is the first step that turns connections into geometry — each net becomes a chain of metal segments and vias, and none of them may touch a neighbour, break a spacing rule, or punch through a gate oxide.

It is also the most classical algorithmic problem in the back end: given a layer stack, a rule set, and two endpoints, find a legal path.

## Definition, and why it is hard

**The routing problem**: under a given metal stack and design rule set, find for every net a connected geometric path that satisfies width, spacing, via, and area rules, with no two nets shorted together.

Two things make it hard. First, it is combinatorial — once path selection is formalised, deciding whether a legal routing exists is NP-complete. Second, it is huge: a mid-size design has hundreds of thousands of nets and tens of millions of graph elements, and the rules vary by layer and direction. Production tools therefore always decompose and iterate rather than solve once.

## Global and detailed: splitting the problem in two

<figure markdown>
  ![The four stages of routing](../assets/figures/fig-routing.svg)
  <figcaption>From pins, global routing first allocates channels on the coarse gcell grid, detailed routing then fixes exact geometry and vias on tracks, and finally DRC and antenna checks run. The red loop is rip-up and reroute: violating nets are torn out and redone until convergence.</figcaption>
</figure>

- **Global routing**: dice the core into gcells and decide only which gcells each net crosses and through which edge. Exact coordinates are unknown, but usage and capacity per cell can be computed, which is what makes congestion control possible. This step decides whether detailed routing has a solution at all.
- **Detailed routing**: place concrete coordinates on each layer's track grid, handling spacing, vias, inter-layer alignment, and every DRC rule. This is the step that actually draws metal.

$$\mathrm{usage}(g)\le \mathrm{capacity}(g)\quad \forall g \in \text{gcells}$$

Global routing satisfies this as far as it can; cells it cannot satisfy are overflow, reported as hotspots.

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

## How fine a rule really is

Design rules are far more than "wires may not be close". A router handles at least four families:

- **Width**: minimum width per layer, plus recommended widths for special nets (clock, power);
- **Spacing**: minimum distance between two wires on the same layer, usually growing with wire width;
- **Notch and end-of-line**: small notches in one shape and wire-end-to-wire-end distances each have their own thresholds;
- **Via rules (enclosure and cut spacing)**: metal must extend a margin around a via, and vias need spacing from each other.

These rules are tabulated in the layered definitions of the tech LEF. Every segment laid down is checked against those tables, which is why detailed routing is two to three orders of magnitude slower than global routing.

## The arithmetic of capacity

A gcell's routing capacity is not arbitrary; it follows from how many tracks the cell holds and how many of them may carry signal:

$$\mathrm{capacity}(g)\approx\sum_{l\in \text{layers}} \mathrm{usable\_tracks}(g,l)$$

"Usable" excludes what the power grid (PDN), macro obstructions (OBS), and existing wires have taken. The thicker the PDN, the less capacity for signal — one more reason the PDN is fixed at floorplan time.

## Algorithms: from maze to negotiation

1. **Maze routing / A\***: treat the routing grid as a graph whose edge weights combine distance and congestion cost, then run A\*. It always finds a solution if one exists, but serves one net at a time and is slow, so it is mainly a repair tool.
2. **Pattern routing**: pre-enumerate a handful of shapes (L, Z, …) and pick the cheapest. Very fast, solves most nets, and is the workhorse of detailed routing.
3. **Rip-up and reroute**: when a net fails or violates a rule, tear out the affected nets and redo them. The key is the ordering and the cost function — naive versions oscillate forever.
4. **Negotiation-based congestion removal**: the idea behind PathFinder. The first iteration lets every net go wherever it likes, overuse included, then raises the cost of overused edges each round so nets yield on their own:

$$c(e)=\bigl(b(e)+h(e)\bigr)\cdot p(e)$$

where $b$ is the base cost (length, layer preference), $h$ is history (accumulated every round an edge is overused, so the router remembers "this spot jams"), and $p$ is the present congestion penalty. As rounds progress, $h$ makes chronically congested edges expensive and nets migrate away.

5. **Multi-layer assignment**: with many layers, first decide which layers a net should mainly use, then route within them, splitting one huge 3-D problem into several 2-D ones.

"Allow violations first, remove them gradually" is the shared philosophy: rather than guarding every rule up front and ending with no solution, let a solution exist and then push it toward legality through cost.

Net ordering matters just as much. Route clocks and critical signals first — they are pickiest about length and layer — then ordinary signals, and leave genuinely stuck nets to maze routing or manual intervention. With the wrong order, easy nets grab the only channel the critical net could have used.

## Global passes, detailed fails

This puzzle confuses everyone at first: global routing reports zero overflow, yet detailed routing produces a pile of spacing violations. The two have different resolution:

- Global routing only knows whether one more wire fits in a cell. It does not know which track a wire takes or how many cells a via consumes;
- Detailed routing must quantise everything to real track and via dimensions. A channel that fit "just barely" on the coarse grid is half a pitch short once it lands.

The fix is not more iterations but going back to placement and floorplan: lower utilization, spread pins, leave channels around macros.

## Antenna effects

During plasma etch, long metal behaves like an antenna collecting charge. With nowhere to go, the charge builds a voltage across the gate oxide and can rupture it. The check uses the antenna ratio:

$$\frac{A_{\text{metal}}}{A_{\text{gate}}}\le \text{ratio}_{\max}$$

Two repairs exist: **layer jumping** (route the long metal up to a higher layer partway, or break it and reconnect from another layer, shortening the segment that reaches the gate) and **diode insertion** (place a reverse-biased diode near the gate to bleed the charge). OpenROAD reports over-limit nets with `check_antennas` and can insert fixes automatically.

## A pass through routing in OpenROAD

```tcl
# Restrict signal layers; expect no warnings, though a layer without track definitions errors here
set_routing_layers -signal met1-met5

# Global routing with up to 30 congestion iterations; overflow should fall each round and converge
global_route -congestion_iterations 30

# Detailed routing, writing DRCs to a report; an empty file means clean
detailed_route -output_drc reports/route_drc.rpt

# Antenna check; lists over-limit nets and their layers, normally empty at this scale
check_antennas

# Wirelength summary; compare with the placement HPWL, the real value is always larger
report_wire_length
```

Our design has about a dozen nets including ports, and five cells, so routing finishes in under a second and `route_drc.rpt` is empty. A real design's log is much longer: global routing reports overflow per round, detailed routing reports iterations and violation classes (open, short, spacing), and only then the tidy zero.

The result at this scale is equally plain: cells fit in one or two rows, most nets reach each other on met1 or met2, via counts are single digits, and total metal is far shorter than the core edge. It will not teach you congestion, but it confirms the toolchain runs end to end and the report format is one you can read.

| Metric | Meaning | What to watch |
| --- | --- | --- |
| wirelength | total metal length | compare with HPWL; usually 1.5–3× larger |
| via count | total vias | affects yield and resistance, fewer is better |
| DRC count | number of violations | must be zero before signoff |
| congestion overflow | excess demand per gcell | the curve that defines convergence |
| antenna violations | nets over the antenna ratio | should be zero, or already auto-repaired |
| runtime | wall-clock time | seconds for small designs, hours at 100k cells |

!!! note "Why wirelength dwarfs HPWL"
    HPWL is a bounding box: it assumes straight lines with no detours. Real wires fold back in orthogonal directions, avoid obstructions, change layers through vias, and obey track and spacing rules. A factor of 1.5–3 is normal; much more usually means placement spread related cells too far apart.

!!! tip "The two most common reasons routing fails"
    First, **utilization too high**: there is no white space left to detour through. Second, **pin density too high**: one gcell holds too many pins and no amount of rip-up opens a path. The fixes are to go back to placement and lower utilization or enlarge the core, and to adjust the floorplan or macro positions so pins spread out. Fighting it inside routing is usually wasted effort.

## How slack drives routing decisions

A router does not treat every wire equally; the global priority signal it works from is slack.

<figure markdown>
  ![Slack is the routing engine's global priority signal](../assets/figures/sta/slack-05-routing-priority.webp)
  <figcaption>The slack of every path from STA is consumed in four places: the timing report sorts by slack and lists the worst N paths; routing feedback turns slack into a net weight $w_e=1+\beta/\max(\varepsilon,\text{slack}_e)$, the smaller the slack the larger the weight; the timing preemption test $\text{slack}_{\text{crit}}+\text{margin}<\text{slack}_{\text{norm}}$ lets a critical wire take resources from a non-critical one; and rip-up and re-route orders by slack, tearing up the largest first. One slack number, four decisions.</figcaption>
</figure>

## Halo: why neighbouring wires need room

Spacing is not an aesthetic question but a capacitance one: the closer two wires run, the larger the coupling capacitance, and crosstalk and delay follow it.

<figure markdown>
  ![Where the halo comes from](../assets/figures/routing/routing-halo-01-origin.webp)
  <figcaption>On the left, grid-based routing: every wire sits on a track, spacing follows the tracks, and coupling is computable. On the right, gridless routing with variable spacing: a wire may sit anywhere, so the spacing $s$ becomes a continuous variable while coupling capacitance rises as $1/s$ — the more freedom, the more an explicit penalty is needed to push wires apart, or the optimiser will pack them onto the shortest path.</figcaption>
</figure>

<figure markdown>
  ![Writing the halo penalty term](../assets/figures/routing/routing-halo-02-cost-term.webp)
  <figcaption>Add one term to the cost: $\text{cost}(e)=w_{\text{len}}\cdot\text{length}+w_{\text{cong}}\cdot\text{congestion}+w_{\text{halo}}\cdot\text{halo}(e)$, where $\text{halo}(e)=\sum_i 1/\max(s_{\min},s_i)^2$ turns the spacing to each neighbour into a penalty that decays with distance. The footnote gives the two ways tuning fails: too small a $w_{\text{halo}}$ is no constraint at all and wires bunch up; too large and the router would rather detour than come close, degrading both wirelength and congestion.</figcaption>
</figure>

<figure markdown>
  ![How the penalty drives the iterations](../assets/figures/routing/routing-halo-03-iteration.webp)
  <figcaption>The process can be quantified: round 0 has wires squeezed to $s=1.0\,s_{\min}$ with the halo penalty at its highest; round $k$ has them pushed out to $s=1.8\,s_{\min}$ with the penalty falling but still adjusting; at convergence $s\ge 2.5\,s_{\min}$, no spacing violations remain, and $\sum\text{halo}(e)$ decreases monotonically along the iterations. The stopping rule at the bottom: zero spacing violations, or a total cost change below a threshold for $K$ consecutive rounds.</figcaption>
</figure>

## Next

The wires are drawn, `route_drc.rpt` is empty, and timing has been re-reported. But this is still an in-process estimate: the router used a simplified RC model and checked only part of the rules. The real verdict comes from an independent signoff flow, in [3.5 Signoff and Handoff](12-signoff.md).

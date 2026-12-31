---
title: Routing
description: Turning every net into metal under the layer stack and design rules: gcell allocation in global routing, tracks and vias in detailed routing, PathFinder-style rip-up and reroute, and how antenna violations are fixed.
---

# Routing

Everything before this point was still "logical" arrangement: cells have sizes and coordinates, the clock has a tree. Routing is the first step that turns connections into geometry — each net becomes a chain of metal segments and vias, and none of them may touch a neighbour, break a spacing rule, or punch through a gate oxide.

It is also the most classical algorithmic problem in the back end: given a layer stack, a rule set, and two endpoints, find a legal path.

## 1. The problem, the layers, the capacity

This group splits the routing problem itself: why it is hard, the two layers, the vocabulary and the rules, and where capacity comes from.

### Definition, and why it is hard

**The routing problem**: under a given metal stack and design rule set, find for every net a connected geometric path that satisfies width, spacing, via, and area rules, with no two nets shorted together.

Two things make it hard. First, it is combinatorial — once path selection is formalised, deciding whether a legal routing exists is NP-complete. Second, it is huge: a mid-size design has hundreds of thousands of nets and tens of millions of graph elements, and the rules vary by layer and direction. Production tools therefore always decompose and iterate rather than solve once.

### Global and detailed: splitting the problem in two

<figure markdown>
  ![The four stages of routing](../assets/figures/fig-routing.svg)
  <figcaption markdown="1">From pins, global routing first allocates channels on the coarse gcell grid, detailed routing then fixes exact geometry and vias on tracks, and finally DRC and antenna checks run. The red loop is rip-up and reroute: violating nets are torn out and redone until convergence.</figcaption>
</figure>

- **Global routing**: dice the core into gcells and decide only which gcells each net crosses and through which edge. Exact coordinates are unknown, but usage and capacity per cell can be computed, which is what makes congestion control possible. This step decides whether detailed routing has a solution at all.
- **Detailed routing**: place concrete coordinates on each layer's track grid, handling spacing, vias, inter-layer alignment, and every DRC rule. This is the step that actually draws metal.

$$\mathrm{usage}(g)\le \mathrm{capacity}(g)\quad \forall g \in \text{gcells}$$

Global routing satisfies this as far as it can; cells it cannot satisfy are overflow, reported as hotspots.

Routing really runs five steps, and global and detailed are only two adjacent ones.

<figure markdown>
  ![The five steps of routing](../assets/figures/routing/route-steps-01-five-steps.webp)
  <figcaption markdown="1">Five steps: preparation (read the DEF, process files, and timing constraints; build the grid and resource graph) → global routing (plan the rough path on the grid) → detailed routing (assign concrete tracks and vias) → spacing and short repair (local detours or layer changes) → post-route optimization (compress wirelength, fix timing). The line underneath is the point: adjacent steps loop back into each other, so this is not a one-way pipeline.</figcaption>
</figure>

<figure markdown>
  ![Global routing: planning the path on a grid](../assets/figures/routing/route-steps-02-global.webp)
  <figcaption markdown="1">Global routing cuts the die into G-cell tiles and decides only which tiles each net roughly passes through and how much capacity it consumes per tile — no actual metal is drawn. Capacity and congestion are what it cares about: each net is annotated with used over total capacity, and an over-capacity tile is a warning that detailed routing will fail there later.</figcaption>
</figure>

<figure markdown>
  ![Detailed routing: turning paths into real metal](../assets/figures/routing/route-steps-03-detailed.webp)
  <figcaption markdown="1">Detailed routing turns the global path into real geometry: assign segments to specific tracks, insert vias where layers change, and connect the wire to the standard-cell pins. This step must obey every layer's design rules, which is why a route that "looked available" in global routing can be impossible here.</figcaption>
</figure>

<figure markdown>
  ![Post-route checks: spacing violations and repair](../assets/figures/routing/route-steps-04-post-check.webp)
  <figcaption markdown="1">After routing, check item by item: spacing violations (two wires too close), shorts (different nets joined), and opens (a connection that should exist and does not). Repair means local detours or layer changes, and each change forces a re-check of the affected region — which is why routing rarely converges in one pass.</figcaption>
</figure>

### Vocabulary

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
  ![What a net is](../assets/figures/routing/net-01-definition.webp)
  <figcaption markdown="1">A net is the electrical connection shared by one driver and all of its loads. In the example, A drives B and C, which counts as one net (net1, fanout=2); D drives a flip-flop, another net (net2); the segment crossing a module boundary is net3. The footnote states the convention: nets are counted from connection relationships, not pin counts, so several loads on one signal remain one net.</figcaption>
</figure>

<figure markdown>
  ![How many nets, counted by fanout](../assets/figures/routing/net-02-count.webp)
  <figcaption markdown="1">Nets are counted as $\text{N\_net}=\text{total pins}-\text{repeated driver count}$; the example has 4 pins and 3 connection relationships, hence 3 nets. The fanout histogram on the right (values illustrative, not measured) shows that most nets drive only one or two loads and the average fanout is small, while the few high-fanout nets are exactly the ones that need Steiner trees and negotiated congestion to allocate resources.</figcaption>
</figure>

<figure markdown>
  ![The routing region: layers, tracks, and vias](../assets/figures/routing/route-layers-01-track-via.webp)
  <figcaption markdown="1">Routing happens in a stack of metal layers: the preferred direction alternates between adjacent layers (horizontal, vertical), every wire must sit on a track in its own layer, and changing layers requires a via; the area occupied by standard cells leaves routing channels above. Upper layers have wider wires and lower resistance, which suits long-distance and global nets, but a via is itself a source of resistance and yield risk.</figcaption>
</figure>

### How fine a rule really is

Design rules are far more than "wires may not be close". A router handles at least four families:

- **Width**: minimum width per layer, plus recommended widths for special nets (clock, power);
- **Spacing**: minimum distance between two wires on the same layer, usually growing with wire width;
- **Notch and end-of-line**: small notches in one shape and wire-end-to-wire-end distances each have their own thresholds;
- **Via rules (enclosure and cut spacing)**: metal must extend a margin around a via, and vias need spacing from each other.

These rules are tabulated in the layered definitions of the tech LEF. Every segment laid down is checked against those tables, which is why detailed routing is two to three orders of magnitude slower than global routing.

### The arithmetic of capacity

A gcell's routing capacity is not arbitrary; it follows from how many tracks the cell holds and how many of them may carry signal:

$$\mathrm{capacity}(g)\approx\sum_{l\in \text{layers}} \mathrm{usable\_tracks}(g,l)$$

"Usable" excludes what the power grid (PDN), macro obstructions (OBS), and existing wires have taken. The thicker the PDN, the less capacity for signal — one more reason the PDN is fixed at floorplan time.

## 2. Algorithms and a first full pass

How a tool actually finds paths: the algorithm family, the failures between the two layers, the antenna rule, and one complete command-line pass.

### Algorithms: from maze to negotiation

1. **Maze routing / A\***: treat the routing grid as a graph whose edge weights combine distance and congestion cost, then run A\*. It always finds a solution if one exists, but serves one net at a time and is slow, so it is mainly a repair tool.
2. **Pattern routing**: pre-enumerate a handful of shapes (L, Z, …) and pick the cheapest. Very fast, solves most nets, and is the workhorse of detailed routing.
3. **Rip-up and reroute**: when a net fails or violates a rule, tear out the affected nets and redo them. The key is the ordering and the cost function — naive versions oscillate forever.
4. **Negotiation-based congestion removal**: the idea behind PathFinder. The first iteration lets every net go wherever it likes, overuse included, then raises the cost of overused edges each round so nets yield on their own:

$$c(e)=\bigl(b(e)+h(e)\bigr)\cdot p(e)$$

where $b$ is the base cost (length, layer preference), $h$ is history (accumulated every round an edge is overused, so the router remembers "this spot jams"), and $p$ is the present congestion penalty. As rounds progress, $h$ makes chronically congested edges expensive and nets migrate away.

5. **Multi-layer assignment**: with many layers, first decide which layers a net should mainly use, then route within them, splitting one huge 3-D problem into several 2-D ones.

"Allow violations first, remove them gradually" is the shared philosophy: rather than guarding every rule up front and ending with no solution, let a solution exist and then push it toward legality through cost.

Net ordering matters just as much. Route clocks and critical signals first — they are pickiest about length and layer — then ordinary signals, and leave genuinely stuck nets to maze routing or manual intervention. With the wrong order, easy nets grab the only channel the critical net could have used.

### Global passes, detailed fails

This puzzle confuses everyone at first: global routing reports zero overflow, yet detailed routing produces a pile of spacing violations. The two have different resolution:

- Global routing only knows whether one more wire fits in a cell. It does not know which track a wire takes or how many cells a via consumes;
- Detailed routing must quantise everything to real track and via dimensions. A channel that fit "just barely" on the coarse grid is half a pitch short once it lands.

The fix is not more iterations but going back to placement and floorplan: lower utilization, spread pins, leave channels around macros.

### Antenna effects

During plasma etch, long metal behaves like an antenna collecting charge. With nowhere to go, the charge builds a voltage across the gate oxide and can rupture it. The check uses the antenna ratio:

$$\frac{A_{\text{metal}}}{A_{\text{gate}}}\le \text{ratio}_{\max}$$

Two repairs exist: **layer jumping** (route the long metal up to a higher layer partway, or break it and reconnect from another layer, shortening the segment that reaches the gate) and **diode insertion** (place a reverse-biased diode near the gate to bleed the charge). OpenROAD reports over-limit nets with `check_antennas` and can insert fixes automatically.

!!! note "Reference project: RustROAD's router, three loops with three exits"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) arranges the algorithms above into three nested loops: global routing cuts the canvas into gcells and assigns every net a channel sequence by track, penalising congested regions; detailed routing searches track by track inside a channel and changes layers through vias, sorting violations into open, short and spacing so each is repaired differently, with unroutable nets ripped up and rerouted until the violation count reaches zero and the loop exits; antenna repair is a separate outer loop that walks the metal process order checking $\mathrm{AR}=A_{\text{metal}}/A_{\text{gate}}\le \mathrm{CAR}$ and inserts a diode or jumps layers when exceeded — and since a layer jump can create a fresh spacing violation, that loop has to stay small and hand control back to the previous one.
    All three exit on "cleared", not on "ran N rounds". The documentation reports routing plus antenna repair running 33.7× faster than OpenROAD 26Q4, and in the same breath notes that full-chip detailed routing is not yet signoff-certified — today it is signoff inside each block and assembly at the top through LEF abstracts. When reading numbers like that, the second half of the qualifier usually outlasts the number.

<figure markdown>
  ![Antenna check: geometry, ratio, rule, repair](../assets/figures/routing/antenna-01-check.webp)
  <figcaption markdown="1">The antenna check looks at charge accumulated during etch, not at circuit function: the longer the metal reaching a gate, the more charge it collects and the likelier the gate oxide ruptures.</figcaption>
</figure>

- The criterion is the antenna ratio $\mathrm{Ratio}=A_{\text{metal}}(M1)/A_{\text{gate}}(\text{poly})$, accumulated layer by layer in process order.
- Over the limit, DRC reports an antenna violation; the fixes are a layer jump (moving the long metal upstairs) or a reverse-biased diode to bleed the charge.
- Re-run the check afterwards — a layer jump itself changes the ratio on every layer it touches.

### A pass through routing in OpenROAD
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

## 3. Timing and congestion signals

The three signals a router can see before it draws anything: slack, halos, and congestion cost.

### How slack drives routing decisions

A router does not treat every wire equally; the global priority signal it works from is slack.

<figure markdown>
  ![Slack is the routing engine's global priority signal](../assets/figures/sta/slack-05-routing-priority.webp)
  <figcaption markdown="1">One slack number from STA is consumed in four places.

  - The timing report sorts by slack and lists the worst N paths.
  - Routing feedback turns slack into a net weight $w_e=1+\beta/\max(\varepsilon,\text{slack}_e)$, the smaller the slack the larger the weight.
  - The timing preemption test $\text{slack}_{\text{crit}}+\text{margin}<\text{slack}_{\text{norm}}$ lets a critical wire take resources from a non-critical one.
  - Rip-up and re-route orders by slack, tearing up the largest first.
  </figcaption>
</figure>

Beyond ordering and weighting, the same slack also acts as the feedback signal in the loop.

<figure markdown>
  ![The timing feedback loop](../assets/figures/routing/feedback-01-slack-loop.webp)
  <figcaption markdown="1">The timing feedback loop: slack is recomputed, weights are raised, and the loop runs again.

  - Once placement and routing produce a result, real wire and cell delays are extracted and every path's $\text{slack}=T_{\text{req}}-T_{\text{arr}}$ is computed.
  - As long as critical paths have negative slack, net weights are raised by $w_e=1+\beta\cdot(1/\max(\varepsilon,\text{slack}_e))$ and fed back into the placement cost $C$ and A\*'s $h(n)$.
  - Placement and routing then run again until everything is non-negative and timing is declared closed.
  - Footnotes: $\beta$ sets the timing-driven strength, $\varepsilon$ prevents division by zero, and only negative or tightest paths get extra weight.
  </figcaption>
</figure>

### Halo: why neighbouring wires need room

Spacing is not an aesthetic question but a capacitance one: the closer two wires run, the larger the coupling capacitance, and crosstalk and delay follow it.

<figure markdown>
  ![Where the halo comes from](../assets/figures/routing/routing-halo-01-origin.webp)
  <figcaption markdown="1">On the left, grid-based routing: every wire sits on a track, spacing follows the tracks, and coupling is computable. On the right, gridless routing with variable spacing: a wire may sit anywhere, so the spacing $s$ becomes a continuous variable while coupling capacitance rises as $1/s$ — the more freedom, the more an explicit penalty is needed to push wires apart, or the optimiser will pack them onto the shortest path.</figcaption>
</figure>

<figure markdown>
  ![Writing the halo penalty term](../assets/figures/routing/routing-halo-02-cost-term.webp)
  <figcaption markdown="1">How the halo penalty is written, and the two ways tuning it fails.

  - Add one term to the cost: $\text{cost}(e)=w_{\text{len}}\cdot\text{length}+w_{\text{cong}}\cdot\text{congestion}+w_{\text{halo}}\cdot\text{halo}(e)$.
  - The term $\text{halo}(e)=\sum_i 1/\max(s_{\min},s_i)^2$ turns the spacing to each neighbour into a penalty that decays with distance.
  - The footnote gives the two ways tuning fails: too small a $w_{\text{halo}}$ is no constraint at all and wires bunch up; too large and the router would rather detour than come close, degrading both wirelength and congestion.
  </figcaption>
</figure>

<figure markdown>
  ![How the penalty drives the iterations](../assets/figures/routing/routing-halo-03-iteration.webp)
  <figcaption markdown="1">The process can be quantified: round 0 has wires squeezed to $s=1.0\,s_{\min}$ with the halo penalty at its highest; round $k$ has them pushed out to $s=1.8\,s_{\min}$ with the penalty falling but still adjusting; at convergence $s\ge 2.5\,s_{\min}$, no spacing violations remain, and $\sum\text{halo}(e)$ decreases monotonically along the iterations. The stopping rule at the bottom: zero spacing violations, or a total cost change below a threshold for $K$ consecutive rounds.</figcaption>
</figure>

### The four costs of congestion

Congestion is not a synonym for "routing failed"; it is a bill that arrives in layers — first making every wire more expensive, then slowing the iterations, then eating the timing budget, and finally turning into DRC and yield problems.

<figure markdown>
  ![Layer one: detours make wires longer](../assets/figures/routing/congestion-01-detour.webp)
  <figcaption markdown="1">Wires are pushed out of hot regions: they get longer, need more vias, and are forced onto higher metal layers. The two magnitudes given in the figure are +20% to +40% wirelength and +15% to +30% vias. The bottom line states the essence of this layer — congestion does not make routing fail outright; it first makes every wire more expensive.</figcaption>
</figure>

<figure markdown>
  ![Layer two: iterations converge slowly or not at all](../assets/figures/routing/congestion-02-convergence.webp)
  <figcaption markdown="1">Each round raises the congestion cost and pushes nets to detour until $over(n)$ reaches zero at every node: $over=3$ at round 0, $over=1$ during rounds 1–3, and zero only by rounds 4–6. The curve below plots total overflow falling over rounds; the heavier the congestion, the slower the fall, with rounds and runtime growing together — and if overflow is still nonzero past the iteration limit, routing is declared failed.</figcaption>
</figure>

<figure markdown>
  ![Layer three: detours eat the timing budget](../assets/figures/routing/congestion-03-timing-budget.webp)
  <figcaption markdown="1">The same critical path: without congestion its delay is 1.2 ns and slack +0.6 ns; with congestion it is forced to detour, delay grows to 2.1 ns and slack turns to −0.3 ns. The timeline marks "the part the detour ate" separately — congestion is not merely a detour problem, it consumes the margin of the critical path, after which only timing-driven preemption can recover resources.</figcaption>
</figure>

<figure markdown>
  ![Layer four: DRC and yield risk](../assets/figures/routing/congestion-04-drc-yield.webp)
  <figcaption markdown="1">When there is not enough room, wires are squeezed together: neighbours get too close, raising crosstalk and short risk (spacing violations); too many stacked vias bring antenna effects that need diodes or layer jumps; and repeated layer jumps add vias and resistance. The bottom spells out the chain: congestion → detours and squeezing → DRC violations → repair iterations → more area and cost.</figcaption>
</figure>

## 4. Negotiation, rip-up and topology

The kernel of the algorithms: clearing contention with prices instead of prohibitions, when to break a net, how a tree grows, and how to close out afterwards.

### Negotiated congestion: prices instead of prohibitions

<figure markdown>
  ![Negotiated congestion: prices instead of prohibitions](../assets/figures/routing/negotiate-01-price.webp)
  <figcaption markdown="1">Negotiated congestion prices resources instead of prohibiting them.

  - Each resource $n$ keeps three quantities: $\text{usage}(n)$ nets currently on it, $\text{cap}(n)$ its capacity, and $\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$.
  - The cost is $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$, where $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$ accumulates history and $p(n)=1+\gamma\cdot\text{over}(n)$ is the present penalty.
  - Round 0 lets all three nets crowd n5 ($over=3$); rounds 1–2 raise the price and e2 re-routes itself; by round 3 it converges to $over=0$.
  - The footnote is tuning experience: too small a $\mu$ converges slowly, too large pushes wires away from sensible regions too early, and $\gamma$ sets the immediate penalty strength.
  </figcaption>
</figure>

<figure markdown>
  ![A worked example converging in two rounds](../assets/figures/routing/negotiate-02-example.webp)
  <figcaption markdown="1">A computable 3×3 worked example that converges in two rounds.

  - The parameters are $\text{cap}=1$, $b=1$, $\mu=0.5$, $\gamma=1$, with routing in priority order e3 → e2 → e1.
  - Round 0 allows the conflict, so e2 lands on n5 and $over=1$ is not yet converged.
  - Then $h(n5)=0+0.5\times1=0.5$, $p(n5)=1+1\times1=2$, $\text{cost}(n5)=(1+0.5)\times2=3$, and in round 1 e2 detours, giving $over=0$.
  - One sentence at the bottom: negotiation never forbids e2 from using n5, it only raises the price from 1 to 3 and lets e2 do its own arithmetic.
  </figcaption>
</figure>

Written as a flow chart, negotiated congestion is the PathFinder scheme.

<figure markdown>
  ![Negotiated congestion (PathFinder)](../assets/figures/routing/negotiate-03-pathfinder-flow.webp)
  <figcaption markdown="1">The PathFinder flow: initialise, run A\*, tally overuse, then raise prices until it converges.

  - Initialise $h(n)=0$, $p(n)=1$, $\text{usage}(n)=0$.
  - Run A\* for every net with cost $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$; tally $\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$.
  - If everything is zero routing succeeded, otherwise update history and present cost with $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$ and $p(n)=1+\gamma\cdot\text{over}(n)$ and go round again until convergence or the iteration limit.
  - The footer fixes the four symbols: $b$ base cost, $h$ historical congestion, $p$ present penalty, $u$ usage, $c$ capacity.
  </figcaption>
</figure>

### Rip-up and preemption: when to break things

Negotiation waits a round and lets the net re-route itself; when a critical net has no path at all, the wires in its way must be torn up on the spot.

<figure markdown>
  ![Rip-up and re-route: freeing resources directly](../assets/figures/routing/ripup-01-overview.webp)
  <figcaption markdown="1">Rip-up and re-route in four steps, and how it differs from negotiation.

  - A critical net has nowhere to go → compare criticality $\text{priority}(e)=1/\max(\varepsilon,\text{slack}_e)$ (the smaller the slack, the more critical, the later it is torn up).
  - Tear up the blocking net $e_b$ and put it back in the queue.
  - Handle cascades ($e_b$'s new path may in turn displace $e_d$), with a retry cap $N_{\text{cap}}$ to guarantee termination.
  - The comparison at the top matters: negotiation is soft, global, and across rounds; rip-up is hard, local, and immediate.
  </figcaption>
</figure>

<figure markdown>
  ![A rip-up and re-route example](../assets/figures/routing/ripup-02-example.webp)
  <figcaption markdown="1">Both candidate paths for the critical net e3 are occupied (e1 holds n5, e2 holds n8), so A\* finds no legal path. Comparing criticality — e3 at slack −0.5 ns, e2 at +1.0 ns, e1 at +2.0 ns — the least critical e1 is torn up, e3 takes n5, and e1 re-enters the queue; if e1 is blocked again after re-routing, the next-most-slack net is torn up, the retry counter increments, and once it passes $N_{\text{cap}}$ (say 50) the attempt is marked failed.</figcaption>
</figure>

<figure markdown>
  ![A timing-driven preemption example](../assets/figures/routing/preempt-01-example.webp)
  <figcaption markdown="1">Timing-driven preemption: one test, two cases, and a corrected misunderstanding.

  - The test is $\text{slack}(e_{\text{crit}})+\text{margin}<\text{slack}(e_{\text{norm}})$ with margin 0.2 ns in the example.
  - Case one: the critical net e3 has slack −0.8 ns and the non-critical e2 +1.5 ns, so $-0.8+0.2=-0.6<1.5$ holds and e3 keeps n5 while e2 may not preempt.
  - Case two: e3 is not violating but already tight, and $0.1+0.2=0.3<2.0$ holds as well, so e2 is torn up to let e3 keep the short path.
  - The footnote corrects a common misunderstanding: preemption protects the net that is already violating (or about to), it does not let a non-critical net steal from it.
  </figcaption>
</figure>

The full search for a single net becomes a chain of decisions.

<figure markdown>
  ![A\* search for one net and rip-up](../assets/figures/routing/ripup-03-astar-flow.webp)
  <figcaption markdown="1">The full search for a single net: A\* finds a path, rip-up starts when it cannot.

  - The pending net is first collapsed into a Steiner tree topology over its pins, then A\* runs on each tree edge with $f(n)=g(n)+h(n)$ and $h(n)$ the Manhattan distance as the lower bound.
  - Find a path and $\text{usage}(n)$ increments and work continues; find none and rip-up starts — the non-critical nets blocking it are torn up and put back in the search queue, with retries bounded by $N_{\text{cap}}$.
  - The Gridless note at the bottom left adds that without a grid every candidate bend also needs a spacing halo term $\text{cost}(n)=\text{cost}_{\text{base}}(n)+\lambda_{\text{halo}}\cdot\text{overlap}(\text{halo}_n)$.
  </figcaption>
</figure>

### Steiner trees and A\*: topology first, paths second

A multi-pin net answers two questions at once — what shape to build (topology) and which grid points each edge runs through (paths).

<figure markdown>
  ![Steiner tree and A\*: a two-layer division of labour](../assets/figures/routing/steiner-01-division.webp)
  <figcaption markdown="1">How the Steiner tree and A\* divide the labour: skeleton on the left, concrete routing on the right.

  - The Steiner tree owns the topological skeleton: input is all pin coordinates, output is a tree with its tree edges, and the metric is Manhattan distance / HPWL.
  - A\* owns the concrete routing: input is one tree edge's endpoints, the resource graph, and the cost function; output is that edge's actual path; and the metrics are capacity, congestion, delay, and halo.
  - Both "one alone does not work" notes are explicit: A\* alone needs $O(n^2)$ pairwise searches that do not coordinate and readily reuse the same resources, while a Steiner tree alone works in ideal geometric space, knows nothing about capacity or congestion, and can only say the net *should* connect, not that it *can*.
  - The interface between them is the tree edge.
  </figcaption>
</figure>

<figure markdown>
  ![Tree first, then paths: the tree is A\*'s input](../assets/figures/routing/steiner-02-flow.webp)
  <figcaption markdown="1">Three steps: build the Steiner tree (pin coordinates in, $n-1$ tree edges out); run A\* on each tree edge (endpoints, resource graph, and $\text{cost}(n)$ in, the actual path out); then merge the paths and update $\text{usage}(n)$ — sharing at Steiner points is deduplicated so the resources are counted once. The footnote: A\*'s endpoints come from the Steiner tree, and A\*'s cost function comes from the router's congestion and timing models.</figcaption>
</figure>

<figure markdown>
  ![How tree and A\* influence each other](../assets/figures/routing/steiner-03-interplay.webp)
  <figcaption markdown="1">Tree → A\*: shorter tree edges that hug routable geometry shrink A\*'s search space; the placement of shared trunks decides which resources are reused and therefore the congestion pattern; and a tree close to its theoretical lower bound leaves more room for A\* to detour. A\* → tree: a tree edge that fails repeatedly shows the topology is infeasible on the resource graph, so the tree can be rebuilt, the shared trunk moved, or the edge order changed, and the next round builds the tree with the updated congestion information $h(n)$ and $p(n)$. The two layers iterate in alternation.</figcaption>
</figure>

<figure markdown>
  ![One net: the tree fixes topology, A\* fixes routes](../assets/figures/routing/steiner-04-example.webp)
  <figcaption markdown="1">A four-pin net walked through once: p1–p4 are first joined into a tree centred on the Steiner point S(3,2); A\* then runs edge by edge, detouring around obstacles (the p4 branch is pushed away by one at the bottom right); finally the paths are merged and deduplicated at S, counting capacity once. The footnote explains a detail: A\* keeps the Manhattan heuristic, matching the Steiner tree's metric, which keeps it admissible.</figcaption>
</figure>

### Post-route optimization: compress wirelength, fix timing

Routing everything does not end the job; a final pass tidies up without changing the topology.

<figure markdown>
  ![Post-route optimization: timing and wirelength](../assets/figures/routing/route-opt-01-post-route.webp)
  <figcaption markdown="1">Four kinds of action: compress wirelength (straighten unnecessary detours), repair timing (re-route or insert buffers on critical paths), collect the side benefits of compression (less detouring means lower routing demand and power), and repair electromigration (widen wires over the current-density limit or move them to a higher layer). The footnote warns that every change must be followed by a fresh spacing, short, and open check — optimization may not introduce new violations.</figcaption>
</figure>

## Next

The wires are drawn, `route_drc.rpt` is empty, and timing has been re-reported. But this is still an in-process estimate: the router used a simplified RC model and checked only part of the rules. The real verdict comes from an independent signoff flow, in [3.5 Signoff and Handoff](12-signoff.md).

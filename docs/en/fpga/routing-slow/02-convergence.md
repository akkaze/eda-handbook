---
title: "Search, convergence, and measurement"
description: "The cost of one A\\* search, why convergence is a slow loop, how a measured run divides its time, how the four causes multiply, and how all of it compares with ASIC routing."
---

# Search, convergence, and measurement

The remaining two causes are both inside the loop: what one net's search costs, and how many rounds convergence takes.

## Cause 3: the cost of A\* search

Each net is routed with A\*, whose cost function embeds present congestion and historical penalties. A\* is $O(|E_{\text{graph}}|)$ in the worst case — **a single net can walk a large part of the resource graph**.

In open regions the heuristic points at the target and A\* locks on quickly. In congested regions every detour looks plausible, and the open set explodes.

<figure markdown>
  ![Few expansions when open, many when congested](../../assets/figures/fig-routing-astar.svg)
  <figcaption markdown="1">Left is a highway; right is rush-hour maze, where every junction must be inspected before moving on.</figcaption>
</figure>

The heuristic has its own tension: admissibility (never overestimating) limits how hard it can steer. Weighted, inadmissible heuristics (e.g. tuning `ASTAR_WEIGHT`) speed up one search but can cost wirelength and delay, which breeds more congestion and more iterations.

## Cause 4: convergence is a slow loop

The main loop is: **route all nets → count overuse → raise congestion costs → reroute**, until no resource is overused. How fast that converges depends on the cost update policy.

Inside the loop are four moves: PathFinder-style negotiated congestion on top, A\* searching concrete paths below.

<figure markdown>
  ![reticle routing: negotiated congestion and rip-up](../../assets/figures/reticle/reticle-31-routing-loop.webp)
  <figcaption markdown="1">A four-step routing loop, with PathFinder-style negotiation on top and A\* searching concrete paths.</figcaption>
</figure>

- The loop has four steps: build the Steiner tree → A\* path search → congestion cost update → rip-up and re-route, iterating until there are no conflicts.
- The left note explains negotiation: early iterations allow nets to overuse shared resources, and the cost of congested resources rises with each iteration, forcing later searches onto looser paths.
- The right note explains rip-up: when a net cannot be routed, or a critical net needs resources that are taken, unimportant nets are torn up so the critical one goes first, and the torn-up nets rejoin the queue with a retry cap that guarantees termination.
- Footnotes: the Steiner tree builds an approximately optimal shortest connection tree for multi-pin nets, and A\* with Gridless mode supports gridless routing, generating torn-up routes from an occupancy map and spacing rules.

<figure markdown>
  ![Overflow falls, then crawls, and can rebound](../../assets/figures/fig-routing-convergence.svg)
  <figcaption markdown="1">Fast at first, then slow — and it can turn upward. That is the real shape of negotiated routing, not an exaggeration.</figcaption>
</figure>

The parameter is a dilemma: a small $\mu$ needs many rounds; a large $\mu$ pushes nets out of sensible regions and creates fresh conflicts. Worse, the process is **unstable**: more iterations do not guarantee improvement, and on some designs congestion rises late, forcing a choice between continuing and accepting a not-quite-clean solution.

For a single channel it looks like this: make the overused edge expensive, let the most expensive net move, then recount.

<figure markdown>
  ![Three rounds of rip-up and reroute](../../assets/figures/fig-ripup-rounds.svg)
  <figcaption markdown="1">Round 0: three nets squeeze into n5. Round 1: prices rise, nothing moves yet. Round 2: e2 detours via n7 and overuse hits zero.</figcaption>
</figure>

Note the round where prices rise but nothing reroutes: that is how cost information travels, one round later than the decision that needs it.

## Measured: the first pass alone takes hundreds of seconds

reticle's Xilinx 7-series router gives a concrete data point: **the first 5,000 nets of the first routing pass took 553 seconds** (a project measurement, not an official benchmark). A real design has tens of thousands of nets, so the first pass alone can run into thousands of seconds — before any rip-up rounds.

<figure markdown>
  ![553 seconds, and where it goes](../../assets/figures/fig-routing-time.svg)
  <figcaption markdown="1">Most of the time is A\* search; cost updates and the rip-up queue are not negligible either.</figcaption>
</figure>

## How the four causes stack

Put them on one chain and it becomes clear why every stage looks acceptable while the whole is slow.

<figure markdown>
  ![The four causes in a chain](../../assets/figures/fig-routing-stack.svg)
  <figcaption markdown="1">Multiply, not add: $N_{\text{nets}} \times t_{\text{search}} \times k_{\text{rounds}} \approx \text{thousands of seconds}$.</figcaption>
</figure>

| Cause | Mechanism | Why it is slow | Parallelisable? |
| --- | --- | --- | --- |
| Combinatorial complexity | Thousands of nets share one discrete graph | The problem is a hard combinatorial optimisation | Theoretically by divide and conquer, at a quality cost |
| Serial + order dependence | One at a time; early choices change later costs | Parallelism destroys "seeing the latest costs" | Not directly |
| A\* search cost | Node expansion explodes in congestion | Even one search is expensive | Inside one net, with limited gain |
| Iterative convergence | Prices rise per round; rerouting breeds conflicts | Many rounds, no monotone improvement | Rounds are strongly coupled |

Join the whole pipeline into one closed loop and placement and routing are not one-shot: miss timing and the design goes back around.

<figure markdown>
  ![The core flow: from netlist to timing closure](../../assets/figures/reticle/reticle-27-core-flow.webp)
  <figcaption markdown="1">pack → place → route → timing closure, looping back.</figcaption>
</figure>

- pack pushes fine-grained cells into BELs; place runs annealing-style placement whose cost includes wirelength and timing. route is the negotiated loop that rips up and re-routes while resources conflict.
- `timing_closure` computes slack; if closure (timing closure, getting every path's slack non-negative) is not met, timing feedback sends the design back to placement and routing.

- All four stages share the same architecture data (the grid and TileTypes in `.arch`), so every step can compute real delay and occupancy.

Drawn as a pipeline, the same loop shows what each stage produces:

<figure markdown>
  ![Sub-figure A: the overall pipeline](../../assets/figures/reticle/reticle-29-pipeline.webp)
  <figcaption markdown="1">Three stages: place, route, sign off timing.</figcaption>
</figure>

- Placement: analytic → simulated annealing → threshold-accepting refinement, giving every cell a coordinate $(x,y)$.
- Routing: the negotiated congestion loop (A\* plus rip-up and re-route), giving each net its resource path.
- Timing: extraction and STA (static timing analysis), computing every path's slack (the timing margin, required − arrival) and marking the critical ones.

- If slack is negative, timing feedback sends the design back to placement and routing for another pass, and only then are the bitstream and reports emitted.

## Compared with ASIC routing

The same "find a path" task looks very different on the two sides.

<figure markdown>
  ![A tree in continuous space vs a path on a discrete grid](../../assets/figures/fig-routing-asic-vs-fpga.svg)
  <figcaption markdown="1">Left: draw lines on empty ground, just do not crowd. Right: every piece on a fully drawn board must find a route that hits nothing.</figcaption>
</figure>

- **ASIC**: continuous geometry, any angle and position, looser capacity constraints, wirelength and RC as objectives, and fast analytical global routing;
- **FPGA**: a fixed discrete graph, only existing wires and pips, capacity mostly 1, sharp conflicts, and every choice changes what others can use — so conflicts must be negotiated iteratively.

The figures in this chapter come from reticle's own back-end walkthrough. Device structure and the architecture database are in [4.1 FPGA versus ASIC](../fpga-basics/01-inside.md), the toolchain and bitstream generation in [4.2 A Full Pass with nextpnr](../nextpnr/01-nextpnr.md), and where the delay numbers come from in [3.8 Timing Models - Where Delay Comes From](../../backend/timing-model/01-arcs.md).

## One sentence

> Tens of thousands of nets crowd a discrete board of capacity 1; the router can only go one net at a time, and each choice changes the traffic the next net sees; every net must probe around in congestion; and when it jams, prices rise round after round. That product is why routing is slow: $T_{\text{route}} \approx N_{\text{nets}} \times t_{\text{search}} \times k_{\text{rounds}}$.

None of this is an efficiency defect in one stage. It is the structure of finding a globally conflict-free path assignment in a discrete, capacity-limited, highly contended resource space.

To feel the cost yourself, go back to [4.2 A full pass with nextpnr](../nextpnr/01-nextpnr.md) and look at the `Routing` timing in the log; for the theory, [3.4 Routing](../../backend/routing/01-problem.md) covers global versus detailed routing, and the [concept manual](../../concepts/01-design.md) defines congestion and HPWL.

## Next

To walk the toolchain itself again, go back to [4.2 A full pass with nextpnr](../nextpnr/01-nextpnr.md); for the theory, [3.4 Routing](../../backend/routing/01-problem.md) covers the global and detailed division.

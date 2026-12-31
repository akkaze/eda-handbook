---
title: Why FPGA Routing Is Slow
description: Eight conceptual diagrams explaining the four structural causes of slow FPGA routing — coupling, serial negotiation, order dependence, and iterative convergence — plus a comparison with ASIC routing.
---

# Why FPGA Routing Is Slow

In the previous section you ran a full FPGA flow. Synthesis took seconds, placement took tens of seconds, and routing took minutes. That gap is not a bug in one implementation; it follows from the shape of the problem. This section splits "slow" into four causes you can point at, one diagram each.

Keep one formula in mind; everything below unpacks it:

$$
\text{routing time} \;\approx\; \text{nets} \;\times\; \text{cost per search} \;\times\; \text{iterations}
$$

All three factors are large, and they **multiply**.

!!! note "Which router this chapter describes"
    The reference is [reticle](https://github.com/KarpelesLab/reticle) (KarpelesLab), a VHDL / Verilog toolchain written from scratch in Rust with its own FPGA back end: analytic placement plus simulated annealing, and PathFinder negotiated congestion with A\* maze expansion (see its `docs/fpga.md`). It belongs to the same family as nextpnr, so all four causes apply to both; the concrete numbers come from that project's own measurements and shift with version and device.

## First, the two functions: place and route

All four causes land in the same piece of code. reticle's back end splits it into two functions: `place::place()` decides which Site each Cell occupies, `route::route()` decides which chain of Pips each Net uses.

<figure markdown>
  ![Placement legalisation plus annealing, and negotiated-congestion routing over Pips](../assets/figures/reticle/reticle-02-place-and-route.webp)
  <figcaption markdown="1">On the left `place::place()` legalises each cell to the nearest kind-matching Site, then runs simulated annealing (swap / move / macro move) to minimise HPWL; on the right every Net in `route::route()` becomes a chain of Pips, with congestion removed by allowing overuse early and raising the cost of overused resources each round.</figcaption>
</figure>

Placement emits a Placement (Cell → Site); routing emits the set of Pips each Net uses. The constraint is visible in the picture too: a LUT can only sit in a Site with `kind = lut`.

On the placement side the work unfolds into four steps, from global planning down to local annealing:

<figure markdown>
  ![reticle placement: from global planning to local annealing](../assets/figures/reticle/reticle-30-placement-stages.webp)
  <figcaption markdown="1">Four rows for the four placement jobs, with their execution order at the bottom.

  - Global placement solves the continuous optimisation analytically to get rough regions quickly and offers deterministic descent.
  - Simulated annealing moves cells at random, evaluates the cost change, and accepts worse solutions with some probability to escape local optima, with half-perimeter wirelength HPWL as the cost, converging from global exploration to a local optimum as the temperature falls.
  - Threshold accepting differs from probabilistic acceptance in that it only takes moves within a threshold deterministically, enabled by `--place-refine wander`, as a final touch-up before the last placement round.
  - Timing-driven placement folds clock paths, clock skew, and multicycle constraints into the placement estimate so critical paths are optimised first.

  </figcaption>
</figure>

Routing is a loop, and three of the four causes below explain why that loop is slow.

## Cause 1: combinatorial complexity — one net competes with tens of thousands

FPGA routing must find a legal path for every net on a **discrete directed graph** of wires and switches, and two nets cannot share the same resource. This differs fundamentally from ASIC routing: ASICs usually optimise wirelength with Steiner trees in continuous space, while FPGAs can only search a **pre-fixed graph with limited capacity and discrete connectivity**.

Scale makes it worse. On CoreScore 1700, the largest public benchmark, about **89.4% of nets** have default bounding boxes overlapping **more than 10,000** other nets' boxes.

<figure markdown>
  ![One net's bounding box contains thousands of others](../assets/figures/fig-routing-overlap.svg)
  <figcaption markdown="1">Routing a net is not a search on an empty map; it is a choice made on resources that thousands of other nets also want.</figcaption>
</figure>

So the router does not solve many independent path searches. It solves one **tightly coupled global assignment**: every choice changes the resources everyone else can see.

And the router holds more than one graph: logic structure, cell positions, routing resources, timing, clock domains, and module boundaries each have their own, and they constrain one another.

<figure markdown>
  ![Six graphs, one goal](../assets/figures/fig-six-graphs.svg)
  <figcaption markdown="1">Routing reads ③ directly, but is pulled by ② and ④; WNS feeds back into placement and routing.</figcaption>
</figure>

This explains why "find a path for one net" sounds simple while the decision actually sits at the intersection of six sets of constraints.

## Cause 2: negotiation is serial by construction

Almost every mainstream FPGA router uses PathFinder-style **negotiated congestion**: allow overuse first, then remove conflicts by iterative rip-up and reroute. Its serial nature is the structural bottleneck.

Within one iteration the router handles **one net at a time**: route it, update occupancy and costs, then move on. The reason is simple — an early decision **immediately changes** what later nets see, and that short-term memory is exactly what makes negotiation converge.

<figure markdown>
  ![One net at a time: route e1, update costs, route e2, ...](../assets/figures/fig-routing-serial.svg)
  <figcaption markdown="1">Like a ticket office with a single window: you only see the remaining seats after the person in front is done.</figcaption>
</figure>

That also makes it **hard to parallelise**. Route e1 and e2 at the same instant and neither sees the other's choice, so both may claim the same wire.

## Order dependence: change the order, change the answer

Serial execution has a second consequence: results are **sensitive to the processing order**. With the same four nets, starting from e1 or from e4 produces entirely different congestion distributions — and can decide whether the router converges at all.

<figure markdown>
  ![Two orders, two congestion distributions](../assets/figures/fig-routing-order.svg)
  <figcaption markdown="1">First in gets the good seat; change the order and who detours, and how badly, changes with it.</figcaption>
</figure>

The effect is quantified in the literature: in VTR 8, cost differences between orderings can grow **exponentially, up to $10^{20}\times$, after 200 iterations**. Order is not a quality detail; it can decide convergence.

!!! warning "Order sensitivity is not an implementation defect"
    It is inherent to negotiation. The practical response is a fixed seed, a fixed ordering strategy, and a reproducible flow — not the hope that any run will do.

## Cause 3: the cost of A\* search

Each net is routed with A\*, whose cost function embeds present congestion and historical penalties. A\* is $O(|E_{\text{graph}}|)$ in the worst case — **a single net can walk a large part of the resource graph**.

In open regions the heuristic points at the target and A\* locks on quickly. In congested regions every detour looks plausible, and the open set explodes.

<figure markdown>
  ![Few expansions when open, many when congested](../assets/figures/fig-routing-astar.svg)
  <figcaption markdown="1">Left is a highway; right is rush-hour maze, where every junction must be inspected before moving on.</figcaption>
</figure>

The heuristic has its own tension: admissibility (never overestimating) limits how hard it can steer. Weighted, inadmissible heuristics (e.g. tuning `ASTAR_WEIGHT`) speed up one search but can cost wirelength and delay, which breeds more congestion and more iterations.

## Cause 4: convergence is a slow loop

The main loop is: **route all nets → count overuse → raise congestion costs → reroute**, until no resource is overused. How fast that converges depends on the cost update policy.

Inside the loop are four moves: PathFinder-style negotiated congestion on top, A\* searching concrete paths below.

<figure markdown>
  ![reticle routing: negotiated congestion and rip-up](../assets/figures/reticle/reticle-31-routing-loop.webp)
  <figcaption markdown="1">A four-step routing loop, with PathFinder-style negotiation on top and A\* searching concrete paths.

  - The loop has four steps: build the Steiner tree → A\* path search → congestion cost update → rip-up and re-route, iterating until there are no conflicts.
  - The left note explains negotiation: early iterations allow nets to overuse shared resources, and the cost of congested resources rises with each iteration, forcing later searches onto looser paths.
  - The right note explains rip-up: when a net cannot be routed, or a critical net needs resources that are taken, unimportant nets are torn up so the critical one goes first, and the torn-up nets rejoin the queue with a retry cap that guarantees termination.
  - Footnotes: the Steiner tree builds an approximately optimal shortest connection tree for multi-pin nets, and A\* with Gridless mode supports gridless routing, generating torn-up routes from an occupancy map and spacing rules.

  </figcaption>
</figure>

<figure markdown>
  ![Overflow falls, then crawls, and can rebound](../assets/figures/fig-routing-convergence.svg)
  <figcaption markdown="1">Fast at first, then slow — and it can turn upward. That is the real shape of negotiated routing, not an exaggeration.</figcaption>
</figure>

The parameter is a dilemma: a small $\mu$ needs many rounds; a large $\mu$ pushes nets out of sensible regions and creates fresh conflicts. Worse, the process is **unstable**: more iterations do not guarantee improvement, and on some designs congestion rises late, forcing a choice between continuing and accepting a not-quite-clean solution.

For a single channel it looks like this: make the overused edge expensive, let the most expensive net move, then recount.

<figure markdown>
  ![Three rounds of rip-up and reroute](../assets/figures/fig-ripup-rounds.svg)
  <figcaption markdown="1">Round 0: three nets squeeze into n5. Round 1: prices rise, nothing moves yet. Round 2: e2 detours via n7 and overuse hits zero.</figcaption>
</figure>

Note the round where prices rise but nothing reroutes: that is how cost information travels, one round later than the decision that needs it.

## Measured: the first pass alone takes hundreds of seconds

reticle's Xilinx 7-series router gives a concrete data point: **the first 5,000 nets of the first routing pass took 553 seconds** (a project measurement, not an official benchmark). A real design has tens of thousands of nets, so the first pass alone can run into thousands of seconds — before any rip-up rounds.

<figure markdown>
  ![553 seconds, and where it goes](../assets/figures/fig-routing-time.svg)
  <figcaption markdown="1">Most of the time is A\* search; cost updates and the rip-up queue are not negligible either.</figcaption>
</figure>

## How the four causes stack

Put them on one chain and it becomes clear why every stage looks acceptable while the whole is slow.

<figure markdown>
  ![The four causes in a chain](../assets/figures/fig-routing-stack.svg)
  <figcaption markdown="1">Multiply, not add: tens of thousands of nets × hundreds of milliseconds × several rounds.</figcaption>
</figure>

| Cause | Mechanism | Why it is slow | Parallelisable? |
| --- | --- | --- | --- |
| Combinatorial complexity | Thousands of nets share one discrete graph | The problem is a hard combinatorial optimisation | Theoretically by divide and conquer, at a quality cost |
| Serial + order dependence | One at a time; early choices change later costs | Parallelism destroys "seeing the latest costs" | Not directly |
| A\* search cost | Node expansion explodes in congestion | Even one search is expensive | Inside one net, with limited gain |
| Iterative convergence | Prices rise per round; rerouting breeds conflicts | Many rounds, no monotone improvement | Rounds are strongly coupled |

Join the whole pipeline into one closed loop and placement and routing are not one-shot: miss timing and the design goes back around.

<figure markdown>
  ![The core flow: from netlist to timing closure](../assets/figures/reticle/reticle-27-core-flow.webp)
  <figcaption markdown="1">The netlist goes into pack (fine-grained cells pushed into BELs), then place (annealing-style placement whose cost includes wirelength and timing), then route (the negotiated routing loop that rips up and re-routes while resources conflict), and finally into timing_closure; if closure is not met, timing feedback sends it back to placement and routing, closing the loop. All four stages share the same architecture data (the grid and TileTypes in `.arch`), so every step can compute real delay and occupancy.</figcaption>
</figure>

Drawn as a pipeline, the same loop shows what each stage produces:

<figure markdown>
  ![Sub-figure A: the overall pipeline](../assets/figures/reticle/reticle-29-pipeline.webp)
  <figcaption markdown="1">The post-synthesis netlist (IR plus constraints) runs through three stages: (1) analytic placement → simulated annealing → threshold-accepting refinement, producing a coordinate $(x,y)$ for every cell; (2) the negotiated congestion loop (A\* search plus rip-up and re-route), producing each net's resource path — the actual routing; (3) timing extraction and STA, computing every path's slack and identifying the critical paths. If slack is negative, timing feedback sends the design back to placement and routing for another pass, and only then are the bitstream and reports emitted.</figcaption>
</figure>

## Compared with ASIC routing

The same "find a path" task looks very different on the two sides.

<figure markdown>
  ![A tree in continuous space vs a path on a discrete grid](../assets/figures/fig-routing-asic-vs-fpga.svg)
  <figcaption markdown="1">Left: draw lines on empty ground, just do not crowd. Right: every piece on a fully drawn board must find a route that hits nothing.</figcaption>
</figure>

- **ASIC**: continuous geometry, any angle and position, looser capacity constraints, wirelength and RC as objectives, and fast analytical global routing;
- **FPGA**: a fixed discrete graph, only existing wires and pips, capacity mostly 1, sharp conflicts, and every choice changes what others can use — so conflicts must be negotiated iteratively.

The figures in this chapter come from reticle's own back-end walkthrough. Device structure and the architecture database are in [4.1 FPGA versus ASIC](13-fpga-basics.md), the toolchain and bitstream generation in [4.2 A Full Pass with nextpnr](nextpnr/01-nextpnr.md), and where the delay numbers come from in [3.8 Timing Models - Where Delay Comes From](../backend/19-timing-model.md).

## One sentence

> Tens of thousands of nets crowd a discrete board of capacity 1; the router can only go one net at a time, and each choice changes the traffic the next net sees; every net must probe around in congestion; and when it jams, prices rise round after round. Nets × search cost × rounds — that product is why routing is slow.

None of this is an efficiency defect in one stage. It is the structure of finding a globally conflict-free path assignment in a discrete, capacity-limited, highly contended resource space.

To feel the cost yourself, go back to [4.2 A full pass with nextpnr](nextpnr/01-nextpnr.md) and look at the `Routing` timing in the log; for the theory, [3.4 Routing](../backend/routing/01-problem.md) covers global versus detailed routing, and the [concept manual](../concepts.md) defines congestion and HPWL.

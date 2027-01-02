---
title: "Where the time goes: combinatorics and serial negotiation"
description: "Two functions locate the slowness: combinatorial complexity makes one net compete with tens of thousands, negotiated congestion is serial by construction, and the processing order changes the answer."
---

# Where the time goes: combinatorics and serial negotiation

In the previous section you ran a full FPGA flow. Synthesis took seconds, placement took tens of seconds, and routing took minutes. That gap is not a bug in one implementation; it follows from the shape of the problem. This section splits "slow" into four causes you can point at, one diagram each.

Keep one formula in mind; everything below unpacks it:

$$
\text{routing time} \;\approx\; \text{nets} \;\times\; \text{cost per search} \;\times\; \text{iterations}
$$

All three factors are large, and they **multiply**.

!!! note "Which router this chapter describes"
    The reference is [reticle](https://github.com/KarpelesLab/reticle) (KarpelesLab), a VHDL / Verilog toolchain written from scratch in Rust with its own FPGA back end: analytic placement plus simulated annealing, and PathFinder (the classic negotiated-congestion routing algorithm) negotiated congestion with A\* (A-star, heuristic shortest-path search) maze expansion (see its `docs/fpga.md`). It belongs to the same family as nextpnr, so all four causes apply to both; the concrete numbers come from that project's own measurements and shift with version and device.

## First, the two functions: place and route

All four causes land in the same piece of code. reticle's back end splits it into two functions: `place::place()` decides which Site each Cell occupies, `route::route()` decides which chain of Pips each Net uses.

<figure markdown>
  ![Placement legalisation plus annealing, and negotiated-congestion routing over Pips](../../assets/figures/reticle/reticle-02-place-and-route.webp)
  <figcaption markdown="1">On the left `place</figcaption>
</figure>

- :place()` legalises each cell to the nearest kind-matching Site, then runs simulated annealing (swap / move / macro move) to minimise HPWL (half-perimeter wirelength); on the right every Net in `route::route()` becomes a chain of Pips, with congestion removed by allowing overuse early and raising the cost of overused resources each round.

Placement emits a Placement (Cell → Site); routing emits the set of Pips each Net uses. The constraint is visible in the picture too: a LUT can only sit in a Site with `kind = lut`.

On the placement side the work unfolds into four steps, from global planning down to local annealing:

<figure markdown>
  ![reticle placement: from global planning to local annealing](../../assets/figures/reticle/reticle-30-placement-stages.webp)
  <figcaption markdown="1">Four rows for the four placement jobs, with their execution order at the bottom.</figcaption>
</figure>

- Global placement solves the continuous optimisation analytically to get rough regions quickly and offers deterministic descent.
- Simulated annealing moves cells at random, evaluates the cost change, and accepts worse solutions with some probability to escape local optima, with half-perimeter wirelength HPWL as the cost, converging from global exploration to a local optimum as the temperature falls.
- Threshold accepting differs from probabilistic acceptance in that it only takes moves within a threshold deterministically, enabled by `--place-refine wander`, as a final touch-up before the last placement round.
- Timing-driven placement folds clock paths, clock skew, and multicycle constraints into the placement estimate so critical paths are optimised first.

Routing is a loop, and three of the four causes below explain why that loop is slow.

## Cause 1: combinatorial complexity — one net competes with tens of thousands

FPGA routing must find a legal path for every net on a **discrete directed graph** of wires and switches, and two nets cannot share the same resource. This differs fundamentally from ASIC routing: ASICs usually optimise wirelength with Steiner trees (an approximately optimal shortest connection tree for multi-pin nets) in continuous space, while FPGAs can only search a **pre-fixed graph with limited capacity and discrete connectivity**.

Scale makes it worse. On CoreScore 1700, the largest public benchmark, about **89.4% of nets** have default bounding boxes overlapping **more than 10,000** other nets' boxes.

<figure markdown>
  ![One net's bounding box contains thousands of others](../../assets/figures/fig-routing-overlap.svg)
  <figcaption markdown="1">Routing a net is not a search on an empty map; it is a choice made on resources that thousands of other nets also want.</figcaption>
</figure>

So the router does not solve many independent path searches. It solves one **tightly coupled global assignment**: every choice changes the resources everyone else can see.

And the router holds more than one graph: logic structure, cell positions, routing resources, timing, clock domains, and module boundaries each have their own, and they constrain one another.

<figure markdown>
  ![Six graphs, one goal](../../assets/figures/fig-six-graphs.svg)
  <figcaption markdown="1">Routing reads ③ directly, but is pulled by ② and ④; WNS feeds back into placement and routing.</figcaption>
</figure>

This explains why "find a path for one net" sounds simple while the decision actually sits at the intersection of six sets of constraints.

## Cause 2: negotiation is serial by construction

Almost every mainstream FPGA router uses PathFinder-style **negotiated congestion**: allow overuse first, then remove conflicts by iterative rip-up and reroute. Its serial nature is the structural bottleneck.

Within one iteration the router handles **one net at a time**: route it, update occupancy and costs, then move on. The reason is simple — an early decision **immediately changes** what later nets see, and that short-term memory is exactly what makes negotiation converge.

<figure markdown>
  ![One net at a time: route e1, update costs, route e2, ...](../../assets/figures/fig-routing-serial.svg)
  <figcaption markdown="1">Like a ticket office with a single window: you only see the remaining seats after the person in front is done.</figcaption>
</figure>

That also makes it **hard to parallelise**. Route e1 and e2 at the same instant and neither sees the other's choice, so both may claim the same wire.

## Order dependence: change the order, change the answer

Serial execution has a second consequence: results are **sensitive to the processing order**. With the same four nets, starting from e1 or from e4 produces entirely different congestion distributions — and can decide whether the router converges at all.

<figure markdown>
  ![Two orders, two congestion distributions](../../assets/figures/fig-routing-order.svg)
  <figcaption markdown="1">First in gets the good seat; change the order and who detours, and how badly, changes with it.</figcaption>
</figure>

The effect is quantified in the literature: in VTR 8 (Verilog-to-Routing, an open-source academic FPGA flow), cost differences between orderings can grow **exponentially, up to $10^{20}\times$, after 200 iterations**. Order is not a quality detail; it can decide convergence.

!!! warning "Order sensitivity is not an implementation defect"
    It is inherent to negotiation. The practical response is a fixed seed, a fixed ordering strategy, and a reproducible flow — not the hope that any run will do.

## Next

The other two causes live in the loop: what one A\* search costs, and how many rounds convergence takes — [4.3.2 Search, convergence, and measurement](02-convergence.md).

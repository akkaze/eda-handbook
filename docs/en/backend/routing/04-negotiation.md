---
title: "Routing: negotiation, rip-up, and topology"
description: "Negotiated congestion with prices instead of prohibitions, when to break a net, Steiner trees and A* topology choice, and the post-route wirelength and timing cleanup."
---

# Routing: negotiation, rip-up, and topology

The kernel of the algorithms: clearing contention with prices instead of prohibitions, when to break a net, how a tree grows, and how to close out afterwards.

## Negotiated congestion: prices instead of prohibitions

<figure markdown>
  ![Negotiated congestion: prices instead of prohibitions](../../assets/figures/routing/negotiate-01-price.webp)
  <figcaption markdown="1">Negotiated congestion prices resources instead of prohibiting them.</figcaption>
</figure>

- Each resource $n$ keeps three quantities: $\text{usage}(n)$ nets currently on it, $\text{cap}(n)$ its capacity, and $\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$.
- The cost is $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$, where $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$ accumulates history and $p(n)=1+\gamma\cdot\text{over}(n)$ is the present penalty.
- Round 0 lets all three nets crowd n5 ($over=3$); rounds 1–2 raise the price and e2 re-routes itself; by round 3 it converges to $over=0$.
- The footnote is tuning experience: too small a $\mu$ converges slowly, too large pushes wires away from sensible regions too early, and $\gamma$ sets the immediate penalty strength.

<figure markdown>
  ![A worked example converging in two rounds](../../assets/figures/routing/negotiate-02-example.webp)
  <figcaption markdown="1">A computable 3×3 worked example that converges in two rounds.</figcaption>
</figure>

- The parameters are $\text{cap}=1$, $b=1$, $\mu=0.5$, $\gamma=1$, with routing in priority order e3 → e2 → e1.
- Round 0 allows the conflict, so e2 lands on n5 and $over=1$ is not yet converged.
- Then $h(n5)=0+0.5\times1=0.5$, $p(n5)=1+1\times1=2$, $\text{cost}(n5)=(1+0.5)\times2=3$, and in round 1 e2 detours, giving $over=0$.
- One sentence at the bottom: negotiation never forbids e2 from using n5, it only raises the price from 1 to 3 and lets e2 do its own arithmetic.

Written as a flow chart, negotiated congestion is the PathFinder scheme.

<figure markdown>
  ![Negotiated congestion (PathFinder)](../../assets/figures/routing/negotiate-03-pathfinder-flow.webp)
  <figcaption markdown="1">The PathFinder flow: initialise, run A\*, tally overuse, then raise prices until it converges.</figcaption>
</figure>

- Initialise $h(n)=0$, $p(n)=1$, $\text{usage}(n)=0$.
- Run A\* (A-star: best-first shortest-path search guided by a heuristic) for every net with cost $\text{cost}(n)=(b(n)+h(n))\cdot p(n)$; tally $\text{over}(n)=\max(0,\text{usage}(n)-\text{cap}(n))$.
- If everything is zero routing succeeded, otherwise update history and present cost with $h(n)\leftarrow h(n)+\mu\cdot\text{over}(n)$ and $p(n)=1+\gamma\cdot\text{over}(n)$ and go round again until convergence or the iteration limit.
- The footer fixes the four symbols: $b$ base cost, $h$ historical congestion, $p$ present penalty, $u$ usage, $c$ capacity.

## Rip-up and preemption: when to break things

Negotiation waits a round and lets the net re-route itself; when a critical net has no path at all, the wires in its way must be torn up on the spot.

<figure markdown>
  ![Rip-up and re-route: freeing resources directly](../../assets/figures/routing/ripup-01-overview.webp)
  <figcaption markdown="1">Rip-up and re-route in four steps, and how it differs from negotiation.</figcaption>
</figure>

- A critical net has nowhere to go → compare criticality $\text{priority}(e)=1/\max(\varepsilon,\text{slack}_e)$ (the smaller the slack, the more critical, the later it is torn up).
- Tear up the blocking net $e_b$ and put it back in the queue.
- Handle cascades ($e_b$'s new path may in turn displace $e_d$), with a retry cap $N_{\text{cap}}$ to guarantee termination.
- The comparison at the top matters: negotiation is soft, global, and across rounds; rip-up is hard, local, and immediate.

<figure markdown>
  ![A rip-up and re-route example](../../assets/figures/routing/ripup-02-example.webp)
  <figcaption markdown="1">Both candidate paths for the critical net e3 are occupied (e1 holds n5, e2 holds n8), so A\* finds no legal path.</figcaption>
</figure>

- Comparing criticality — e3 at slack −0.5 ns, e2 at +1.0 ns, e1 at +2.0 ns — the least critical e1 is torn up, e3 takes n5, and e1 re-enters the queue; if e1 is blocked again after re-routing, the next-most-slack net is torn up, the retry counter increments, and once it passes $N_{\text{cap}}$ (say 50) the attempt is marked failed.

<figure markdown>
  ![A timing-driven preemption example](../../assets/figures/routing/preempt-01-example.webp)
  <figcaption markdown="1">Timing-driven preemption: one test, two cases, and a corrected misunderstanding.</figcaption>
</figure>

- The test is $\text{slack}(e_{\text{crit}})+\text{margin}<\text{slack}(e_{\text{norm}})$ with margin 0.2 ns in the example.
- Case one: the critical net e3 has slack −0.8 ns and the non-critical e2 +1.5 ns, so $-0.8+0.2=-0.6<1.5$ holds and e3 keeps n5 while e2 may not preempt.
- Case two: e3 is not violating but already tight, and $0.1+0.2=0.3<2.0$ holds as well, so e2 is torn up to let e3 keep the short path.
- The footnote corrects a common misunderstanding: preemption protects the net that is already violating (or about to), it does not let a non-critical net steal from it.

The full search for a single net becomes a chain of decisions.

<figure markdown>
  ![A\* search for one net and rip-up](../../assets/figures/routing/ripup-03-astar-flow.webp)
  <figcaption markdown="1">The full search for a single net: A\* finds a path, rip-up starts when it cannot.</figcaption>
</figure>

- The pending net is first collapsed into a Steiner tree topology (a shortest connection tree that may add branch points beyond the pins) over its pins, then A\* runs on each tree edge with $f(n)=g(n)+h(n)$ and $h(n)$ the Manhattan distance as the lower bound.
- Find a path and $\text{usage}(n)$ increments and work continues; find none and rip-up starts — the non-critical nets blocking it are torn up and put back in the search queue, with retries bounded by $N_{\text{cap}}$.
- The Gridless note at the bottom left adds that without a grid every candidate bend also needs a spacing halo term $\text{cost}(n)=\text{cost}_{\text{base}}(n)+\lambda_{\text{halo}}\cdot\text{overlap}(\text{halo}_n)$.

## Steiner trees and A\*: topology first, paths second

A multi-pin net answers two questions at once — what shape to build (topology) and which grid points each edge runs through (paths).

<figure markdown>
  ![Steiner tree and A\*: a two-layer division of labour](../../assets/figures/routing/steiner-01-division.webp)
  <figcaption markdown="1">How the Steiner tree and A\* divide the labour: skeleton on the left, concrete routing on the right.</figcaption>
</figure>

- The Steiner tree owns the topological skeleton: input is all pin coordinates, output is a tree with its tree edges, and the metric is Manhattan distance / HPWL (half-perimeter wirelength: half the perimeter of the bounding box around the pins, a wirelength lower bound).
- A\* owns the concrete routing: input is one tree edge's endpoints, the resource graph, and the cost function; output is that edge's actual path; and the metrics are capacity, congestion, delay, and halo.
- Both "one alone does not work" notes are explicit: A\* alone needs $O(n^2)$ pairwise searches that do not coordinate and readily reuse the same resources, while a Steiner tree alone works in ideal geometric space, knows nothing about capacity or congestion, and can only say the net *should* connect, not that it *can*.
- The interface between them is the tree edge.

<figure markdown>
  ![Tree first, then paths: the tree is A\*'s input](../../assets/figures/routing/steiner-02-flow.webp)
  <figcaption markdown="1">Three steps</figcaption>
</figure>

- build the Steiner tree (pin coordinates in, $n-1$ tree edges out); run A\* on each tree edge (endpoints, resource graph, and $\text{cost}(n)$ in, the actual path out); then merge the paths and update $\text{usage}(n)$ — sharing at Steiner points is deduplicated so the resources are counted once.

- The footnote: A\*'s endpoints come from the Steiner tree, and A\*'s cost function comes from the router's congestion and timing models.

<figure markdown>
  ![How tree and A\* influence each other](../../assets/figures/routing/steiner-03-interplay.webp)
  <figcaption markdown="1">Tree → A\*</figcaption>
</figure>

- shorter tree edges that hug routable geometry shrink A\*'s search space; the placement of shared trunks decides which resources are reused and therefore the congestion pattern; and a tree close to its theoretical lower bound leaves more room for A\* to detour.

- A\* → tree: a tree edge that fails repeatedly shows the topology is infeasible on the resource graph, so the tree can be rebuilt, the shared trunk moved, or the edge order changed, and the next round builds the tree with the updated congestion information $h(n)$ and $p(n)$.
- The two layers iterate in alternation.

<figure markdown>
  ![One net: the tree fixes topology, A\* fixes routes](../../assets/figures/routing/steiner-04-example.webp)
  <figcaption markdown="1">A four-pin net, walked once.</figcaption>
</figure>

- p1–p4 are first joined into a tree centred on the Steiner point S(3,2).
- A\* then runs edge by edge, detouring around obstacles (the p4 branch is pushed away by one at the bottom right).
- The paths are merged and deduplicated at S, so the shared capacity is counted once.

- The footnote explains a detail: A\* keeps the Manhattan heuristic, matching the Steiner tree's metric, which keeps it admissible.

## Post-route optimization: compress wirelength, fix timing

Routing everything does not end the job; a final pass tidies up without changing the topology.

<figure markdown>
  ![Post-route optimization: timing and wirelength](../../assets/figures/routing/route-opt-01-post-route.webp)
  <figcaption markdown="1">Four kinds of action</figcaption>
</figure>

- compress wirelength (straighten unnecessary detours), repair timing (re-route or insert buffers on critical paths), collect the side benefits of compression (less detouring means lower routing demand and power), and repair electromigration (widen wires over the current-density limit or move them to a higher layer).

- The footnote warns that every change must be followed by a fresh spacing, short, and open check — optimization may not introduce new violations.

## Controller and workers: how the loop turns

Negotiation, rip-up, and A\* are all local mechanisms; what strings them together is a feedback loop in which the number and type of DRVs (design rule violations still on the layout) decide the next round.

<figure markdown>
  ![Controller, workers, and the state-machine feedback loop](../../assets/figures/routing/tritonroute-02-feedback-loop.webp)
  <figcaption markdown="1">`FlexDR` picks the strategy, `FlexDRWorker` executes it, and `FlexGCWorker` feeds the DRV result back into the state machine.</figcaption>
</figure>

- **Controller layer**: `TritonRoute` is the entry and Tcl API (`initDesign` → `initGuide` → `pa` → `ta` → `dr`), and `FlexDR` owns tile generation, parallel workers, and iteration control.
- **State machine**: `FlexDRFlow` has four states — OPTIMIZATION (full ripup), STUBBORN (NEARDRC only, 1×1 GCells), GUIDES (2×2 GCells, long runs first), and SKIP (parameters unchanged, so the round is skipped).
- **Worker layer**: 3D grid A\* on `FlexGridGraph`, with node cost built from `fixedShapeCost` / `routeShapeCost` / `markerCost` / `viaCost` / `wrong-way`.
- **Feedback**: `FlexGCWorker` checks DRC on the real layout and moves up or down a gear on the DRV count — no progress with unchanged parameters jumps to SKIP, and only below the threshold are the parameters relaxed.

## Next

The wires are drawn, `route_drc.rpt` is empty, and timing has been re-reported. But this is still an in-process estimate: the router used a simplified RC model and checked only part of the rules. The real verdict comes from an independent signoff flow, in [3.5 Signoff and Handoff](../signoff/01-two-stages.md).

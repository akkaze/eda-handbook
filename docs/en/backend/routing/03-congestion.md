---
title: "Routing: timing and congestion signals"
description: "How slack becomes a routing weight, how the halo penalty pushes wires apart, and the four costs of congestion from detours to yield."
---

# Routing: timing and congestion signals

The three signals a router can see before it draws anything: slack (the timing margin: arrival time minus required time, negative meaning a violation), halos, and congestion cost.

## How slack drives routing decisions

A router does not treat every wire equally; the global priority signal it works from is slack.

<figure markdown>
  ![Slack is the routing engine's global priority signal](../../assets/figures/sta/slack-05-routing-priority.webp)
  <figcaption markdown="1">One slack number from STA is consumed in four places.</figcaption>
</figure>

- The timing report sorts by slack and lists the worst N paths.
- Routing feedback turns slack into a net weight $w_e=1+\beta/\max(\varepsilon,\text{slack}_e)$, the smaller the slack the larger the weight.
- The timing preemption test $\text{slack}_{\text{crit}}+\text{margin}<\text{slack}_{\text{norm}}$ lets a critical wire take resources from a non-critical one.
- Rip-up and re-route orders by slack, tearing up the largest first.

Beyond ordering and weighting, the same slack also acts as the feedback signal in the loop.

<figure markdown>
  ![The timing feedback loop](../../assets/figures/routing/feedback-01-slack-loop.webp)
  <figcaption markdown="1">The timing feedback loop: slack is recomputed, weights are raised, and the loop runs again.</figcaption>
</figure>

- Once placement and routing produce a result, real wire and cell delays are extracted and every path's $\text{slack}=T_{\text{req}}-T_{\text{arr}}$ is computed.
- As long as critical paths have negative slack, net weights are raised by $w_e=1+\beta\cdot(1/\max(\varepsilon,\text{slack}_e))$ and fed back into the placement cost $C$ and A\*'s $h(n)$.
- Placement and routing then run again until everything is non-negative and timing is declared closed.
- Footnotes: $\beta$ sets the timing-driven strength, $\varepsilon$ prevents division by zero, and only negative or tightest paths get extra weight.

## Halo: why neighbouring wires need room

Hence the halo (the minimum clearance reserved around every wire): spacing is not an aesthetic question but a capacitance one, and the closer two wires run, the larger the coupling capacitance, with crosstalk and delay following it.

<figure markdown>
  ![Where the halo comes from](../../assets/figures/routing/routing-halo-01-origin.webp)
  <figcaption markdown="1">On the left, grid-based routing: every wire sits on a track, spacing follows the tracks, and coupling is computable.</figcaption>
</figure>

- On the right, gridless routing with variable spacing: a wire may sit anywhere, so the spacing $s$ becomes a continuous variable while coupling capacitance rises as $1/s$ — the more freedom, the more an explicit penalty is needed to push wires apart, or the optimiser will pack them onto the shortest path.

<figure markdown>
  ![Writing the halo penalty term](../../assets/figures/routing/routing-halo-02-cost-term.webp)
  <figcaption markdown="1">How the halo penalty is written, and the two ways tuning it fails.</figcaption>
</figure>

- Add one term to the cost: $\text{cost}(e)=w_{\text{len}}\cdot\text{length}+w_{\text{cong}}\cdot\text{congestion}+w_{\text{halo}}\cdot\text{halo}(e)$.
- The term $\text{halo}(e)=\sum_i 1/\max(s_{\min},s_i)^2$ turns the spacing to each neighbour into a penalty that decays with distance.
- The footnote gives the two ways tuning fails: too small a $w_{\text{halo}}$ is no constraint at all and wires bunch up; too large and the router would rather detour than come close, degrading both wirelength and congestion.

<figure markdown>
  ![How the penalty drives the iterations](../../assets/figures/routing/routing-halo-03-iteration.webp)
  <figcaption markdown="1">Squeeze, push out, converge.</figcaption>
</figure>

- Round 0: wires squeezed to $s=1.0\,s_{\min}$, halo penalty at its highest.
- Round $k$: pushed out to $s=1.8\,s_{\min}$, penalty falling but still adjusting.
- Convergence: $s\ge 2.5\,s_{\min}$, no spacing violations, and $\sum\text{halo}(e)$ decreasing monotonically.

- The stopping rule at the bottom: zero spacing violations, or a total cost change below a threshold for $K$ consecutive rounds.

## The four costs of congestion

Congestion is not a synonym for "routing failed"; it is a bill that arrives in layers — first making every wire more expensive, then slowing the iterations, then eating the timing budget, and finally turning into DRC and yield problems.

<figure markdown>
  ![Layer one: detours make wires longer](../../assets/figures/routing/congestion-01-detour.webp)
  <figcaption markdown="1">Wires are pushed out of hot regions: they get longer, need more vias, and are forced onto higher metal layers.</figcaption>
</figure>

- The two magnitudes given in the figure are +20% to +40% wirelength and +15% to +30% vias.
- The bottom line states the essence of this layer — congestion does not make routing fail outright; it first makes every wire more expensive.

<figure markdown>
  ![Layer two: iterations converge slowly or not at all](../../assets/figures/routing/congestion-02-convergence.webp)
  <figcaption markdown="1">Each round raises the congestion cost and pushes nets to detour until $over(n)$ reaches zero at every node: $over=3$ at round 0, $over=1$ during rounds 1–3, and zero only by rounds 4–6.</figcaption>
</figure>

- The curve below plots total overflow falling over rounds; the heavier the congestion, the slower the fall, with rounds and runtime growing together — and if overflow is still nonzero past the iteration limit, routing is declared failed.

<figure markdown>
  ![Layer three: detours eat the timing budget](../../assets/figures/routing/congestion-03-timing-budget.webp)
  <figcaption markdown="1">The same critical path: without congestion its delay is 1.2 ns and slack +0.6 ns; with congestion it is forced to detour, delay grows to 2.1 ns and slack turns to −0.3 ns.</figcaption>
</figure>

- The timeline marks "the part the detour ate" separately — congestion is not merely a detour problem, it consumes the margin of the critical path, after which only timing-driven preemption can recover resources.

<figure markdown>
  ![Layer four: DRC and yield risk](../../assets/figures/routing/congestion-04-drc-yield.webp)
  <figcaption markdown="1">Not enough room, three kinds of damage.</figcaption>
</figure>

- Neighbours too close: crosstalk and short risk, i.e. spacing violations.
- Too many stacked vias: antenna effects that need diodes or layer jumps.
- Repeated layer jumps: extra vias and extra resistance.

- The bottom spells out the chain: congestion → detours and squeezing → DRC violations → repair iterations → more area and cost.

## Next

With the signals in hand, the next page looks at the kernel that uses them: negotiation, rip-up and topology — [3.4.4 Negotiation, rip-up, and topology](04-negotiation.md).

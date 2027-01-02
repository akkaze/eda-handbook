---
title: Floorplanning and Placement
description: From die and core sizing to global placement and legalization: the HPWL objective, the geometric constraints of row-based placement, four algorithm families, and an OpenROAD command chain you can type in.
---

# Floorplanning and Placement

Before routing comes a coordinate for every cell in the netlist. That sounds like "moving boxes around", but it sets the ceiling for everything that follows: wires too long can never be timed, cells too dense can never be routed no matter how long the router rip-ups, and a pin on the wrong edge sends a signal halfway around the die.

This section first states what placement optimises and which geometry constrains it, then gives a copyable OpenROAD command chain.

## What placement actually solves

The input is a gate-level netlist plus every cell's size (width and height come from LEF — library exchange format, the cell's abstract geometry: outline size and pin locations). The output is $(x,y)$ and a mirror flag per cell. Four things must hold at once: short wires, good timing, low congestion, sane density. They conflict — packing logically related cells together shortens wires but pushes local density past what the router can survive.

The usual formulation makes wirelength the objective and density a penalty:

$$\min \; \mathrm{HPWL}(P) \;+\; \lambda \cdot \mathrm{density\_overflow}(P)$$

where $P$ is the set of all cell positions and $\lambda$ is a penalty factor (real tools ramp this weight up over iterations). Wirelength is approximated by half-perimeter wirelength (HPWL): the bounding box of a net's endpoints, width plus height.

<figure markdown>
  ![HPWL bounding box](../assets/figures/fig-hpwl.svg)
  <figcaption markdown="1">The pale dashed box is the bounding box of the five cells on one net; HPWL depends only on the extreme endpoints, so moving interior cells changes nothing. The formula on the right defines one net and the total.</figcaption>
</figure>

$$\mathrm{HPWL}(n)=\bigl(\max_{i\in n}x_i-\min_{i\in n}x_i\bigr)+\bigl(\max_{i\in n}y_i-\min_{i\in n}y_i\bigr),\qquad
\mathrm{Total}=\sum_{n}\mathrm{HPWL}(n)$$

HPWL is a lower bound on real wirelength (real wires detour around obstructions and add vias), but it is differentiable and cheap to recompute, which is why nearly every placer uses it as a proxy.

Minimising wirelength alone is not the same as optimising timing, so production placers weight nets: nets on critical paths get larger weights, pulling them closer. This is timing-driven placement. Our example has two levels of logic and no real critical path, so all weights are 1 and it can be read as a pure wirelength problem.

<figure markdown>
  ![The panorama from floorplan to GDSII](../assets/figures/flow/flow-01-tech-panorama.webp)
  <figcaption markdown="1">From floorplan to GDSII there are three refinements, two file formats and three kinds of verification.</figcaption>
</figure>

- Five steps: floorplan → global routing → detailed routing → timing/power/parasitic closure → signoff (the final check before the layout goes to the foundry).
- Three inputs: the PDK gives rules, LEF gives interfaces, the netlist gives connectivity.
- DRC (design rule check), LVS (layout versus schematic: the layout checked against the netlist it came from) and STA (static timing analysis) run throughout, and the flow ends with a GDSII layout.

## Row-based geometry: row, site, core, die

Standard cells may only sit on rows, rows are tiled from sites, and rows are separated by routing resources and power rails. The search space is therefore a diced grid rather than a continuous plane. Four geometric quantities need to be kept apart:

| Concept | Meaning | Who sets it |
| --- | --- | --- |
| die | the full chip boundary, including IO ring and seal ring | given at floorplan time |
| core | the region where cells may sit, inset from the die | `core_space` or IO height |
| utilization | total cell area / core area | you, typically 40%–70% |
| aspect ratio | core height / core width | you, a shape preference |

$$\mathrm{utilization}=\frac{\sum_{c}\mathrm{area}(c)}{\mathrm{area(core)}}$$

Global placement allows overlap and continuous coordinates. Afterwards legalization snaps every cell to the nearest legal row/site and removes overlaps. The snapping displacement raises HPWL, which is why "beautiful global placement, ruined after legalization" is a familiar sight — and why tools run detailed placement (small in-row moves that recover some wirelength) before reporting metrics.

### What legalization does

Legalization fits in three sentences:

1. Sort cells by the $x$ global placement gave them, push each into the nearest row from left to right, shifting along the row when space runs out;
2. if a row is full, push some cells into a neighbouring row (which may change their legal $y$);
3. repeat until no overlap remains, and report the total displacement as the cost.

$$\Delta \mathrm{HPWL}=\mathrm{HPWL}\bigl(P_{\text{legal}}\bigr)-\mathrm{HPWL}\bigl(P_{\text{global}}\bigr)$$

A small delta means the global solution was realistic; a large one usually means the core is too small, the free space inside rows is fragmented, or a few rows absorbed far too much.

## Congestion: the only routing signal placement can see early

The router only learns which channel jams after the fact; placement estimates it on a coarse grid instead. The core is diced into square gcells, each with a fixed routing capacity (from available layers, track count, and preferred direction). Summing the demand of every net crossing a gcell gives:

$$\mathrm{overflow}(g)=\max\bigl(0,\;\mathrm{demand}(g)-\mathrm{capacity}(g)\bigr),\qquad
\mathrm{total\;overflow}=\sum_{g}\mathrm{overflow}(g)$$

The red hotspots in a global routing report are exactly the gcells with large overflow. What placement can do is spread cells away from those regions — lowering local pin density here is an order of magnitude cheaper than patching it later.

## The four jobs of a floorplan

A floorplan fixes the site before placement. Four jobs belong to this step:

1. **Die / core size and utilization**: too large wastes area and wirelength, too small cannot be routed.
2. **IO pin placement**: `place_pins` assigns top-level ports to core edges. Too many pins on one side creates local congestion directly. Our example has five inputs and one output, so this is trivial; a real design must cap pin density per edge.
3. **Macro placement**: our example has no macro, so this job is empty. As soon as an SRAM appears it must be placed by hand — a macro is a hard rectangle that cannot be rotated arbitrarily, and its pins often sit on one side only. Place it badly and a whole ring of cells detours around it, since automatic macro handling is far less mature than standard-cell placement.
4. **First-cut PDN (power delivery network)**: the power grid must exist now, at least stripes plus a ring, or the cells will have nothing to connect to. PDN metal steals signal routing resources, so the earlier it is fixed the better.

!!! note "Fix the site before optimising"
    Die size, pin locations, and macro coordinates set at floorplan time can only be nudged by everything downstream. Re-working the floorplan means re-running placement, CTS, and routing — the most expensive kind of re-work in the back end.

<figure markdown>
  ![One design, three levels of refinement](../assets/figures/place/place-refine-01-three-views.webp)
  <figcaption markdown="1">The same design at three levels of refinement: the floorplan fixes positions, global routing fixes directions, detailed routing fixes widths.</figcaption>
</figure>

- Floorplan fixes die size, block positions, pads (the metal openings that connect to the outside world) and the power ring, and emits a block-level netlist plus area estimate.
- Global routing fixes each layer's direction and rough path, emitting a routing demand assignment without exact wires.
- Detailed routing fixes exact widths, layer assignment and via positions, emitting a manufacturable metal layout.

## Algorithm families

| Method | Core idea | Where it fits | Examples |
| --- | --- | --- | --- |
| Simulated annealing | swap positions randomly, accept worse moves by temperature | classical placement, FPGAs (few, discrete sites) | TimberWolf, VPR |
| Quadratic + analytical spreading | solve a quadratic wirelength model, then push cells apart with density forces | large standard-cell designs, industry mainstream | ePlace, RePlAce |
| Force-directed | treat nets as springs, balance attraction and repulsion | mid-sized designs needing smooth convergence | the Kraftwerk line |
| Nonlinear optimisation | Nesterov gradient descent on a smoothed HPWL | kernels of modern analytical placers | most commercial GPL engines |

They share one skeleton: solve ignoring overlap → measure density overflow → add the penalty and solve again → repeat until overflow is below threshold, then hand over to legalization. The differences are mostly how density is measured and which optimiser is used.

!!! note "Reference project: RustROAD's placement takes the first two rows of that table, one each"
    RustROAD, the physical-implementation module of [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA), is a pure-Rust open-source ASIC back end, and its placement runs in two stretches: macros are first grouped by multi-level dataflow clustering and then annealed, with the cost $C=\mathrm{HPWL}+w_1\cdot\mathrm{halo}+w_2\cdot\mathrm{overlap}$ — the halo is the keep-out ring where no standard cell may sit, and rows crossed by a macro are cut; standard cells then go through ePlace, which writes "even density" as an electrostatic field $\min_q W(q)+\lambda\int(\rho-\rho_{\text{target}})^2$ with force $F=-\nabla W-2\lambda(\rho-\rho_{\text{target}})$, followed by legalization into rows and sites (the documentation quotes under 30 µs for a local legalize).
    One detail is worth reading against the annealing figure below: the randomness is not removed, it is pinned to a constant seed (SplitMix64), so the same netlist with the same parameters yields a DBU-for-DBU identical result — a signoff flow has to be reproducible, so the seed cannot be left to luck. All geometry is i64 DBU (database unit, the smallest length unit of the database, stored as integers): canvas, rows and coordinates carry no floating point, which is the other half of that guarantee. The numbers the documentation reports: against a hand-placed reference, HPWL improves by 2.0%–25.5% and $f_{\max}$ by 18.0%–19.9%.

Analytic placement gives the global view and annealing the local one; in an implementation that division is three stages.

<figure markdown>
  ![Three placement stages: analytic, annealing, threshold accepting](../assets/figures/place/anneal-01-three-stages.webp)
  <figcaption markdown="1">The three placement stages, with the placement cost they all share on the right.</figcaption>
</figure>

- B1 global analytic placement solves the continuous optimisation $\min\sum_e w_e\cdot\text{HPWL}(e)$ to get each cell's rough region quickly.
- B2 simulated annealing accepts worse solutions with probability $P=\exp(-\Delta C/T)$ and converges as the temperature falls with $T_{k+1}=\alpha\cdot T_k$.
- B3 threshold-accepting refinement (Wander) deterministically accepts moves with $\Delta C\le\theta$ for a final pass that avoids annealing prematurely.
- The cost on the right is $C=\lambda_{\text{area}}\cdot C_{\text{area}}+\lambda_{\text{wl}}\cdot C_{\text{wirelength}}+\lambda_{\text{timing}}\cdot C_{\text{timing}}+\lambda_{\text{cong}}\cdot C_{\text{cong}}$, where the timing weight $w_c$ comes from critical-path slack.

<figure markdown>
  ![The simulated annealing inner loop](../assets/figures/place/anneal-02-inner-loop.webp)
  <figcaption markdown="1">One step of the annealing inner loop, with its three parameters on the right.</figcaption>
</figure>

- Each inner step picks a random cell, moves it to a random new position, and computes $\Delta C=C(S')-C(S)$.
- It accepts outright if $\Delta C\le0$, otherwise accepts with probability $P=\exp(-\Delta C/T)$ — that is what lets annealing escape a local optimum.
- After the inner steps are exhausted the temperature drops by $T\leftarrow\alpha\cdot T$ ($\alpha\approx0.95$), and the run ends at $T<T_{\min}$ or after no improvement for a long stretch.
- The three parameters on the right: $T_0$ chosen for an initial acceptance rate near 0.8, $T_{\min}$ the stopping temperature, and $N_{\text{inner}}$ the inner steps per temperature.

<figure markdown>
  ![How the layout evolves as the temperature falls](../assets/figures/place/anneal-03-temperature.webp)
  <figcaption markdown="1">Four temperatures, one annealer.</figcaption>
</figure>

- Hot: almost every move is accepted and the layout roams widely through the solution space.
- Cooling: worse moves are accepted less often and the layout gathers into clusters.
- Cold: only improvements are accepted and it settles into a local optimum.

- The figure explains one thing: annealing's result depends on the cooling schedule and the random seed, so the same netlist can produce different placements.

## A pass through OpenROAD

```tcl
# Read libraries and design: cells gain sizes, the netlist gains connectivity
read_lef  $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef
read_liberty $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog netlist/and_or.v
link_design and_or

# Fix die/core: 40% target utilization, aspect ratio 1, 2 µm core margin; expect the core and die edge lengths
initialize_floorplan -utilization 40 -aspect_ratio 1 -core_space 2 -site sky130_fd_sc_hd

# Put top-level ports on the boundary: met3 for horizontal, met2 for vertical edges; expect six pin coordinates
place_pins -hor_layers met3 -ver_layers met2

# Global placement with target density 0.5; HPWL drops each iteration, final overflow should approach 0
global_placement -density 0.5

# Legalize and refine: cells snap to rows and sites, overlaps disappear
detailed_placement
optimize_mirroring          ;# flip cells to reduce pin-to-pin detours

# Self-check: expect a "no overlaps" style pass message
check_placement

# Area and utilization summary: compare with the 40% you asked for
report_design_area
```

This is the skeleton of a script; substitute your own paths and variables. With five cells, placement finishes instantly. The same commands on a design with tens of thousands of cells take minutes to tens of minutes, and the log shows overflow falling from a few percent to below 0.1%.

## Which metrics to read

| Metric | Meaning | If it is bad |
| --- | --- | --- |
| HPWL | summed bounding-box length over all nets | long wires hurt both timing and power |
| utilization | cell area / core area | too low wastes area; too high leaves no routing room |
| pin density | pins per gcell | the region cannot escape, the router gives up |
| congestion overflow | gcell demand minus capacity | detailed routing produces DRCs or never converges |

"What happens when placement is bad" is very concrete: global routing shows red overflow hotspots, detailed routing still rips up and reroutes hours later, and finally `route_drc.rpt` is nothing but spacing violations. Going back to fix placement is much cheaper than fighting it inside routing.

## How small this example's site really is

Five standard cells means five rectangles in the core: `nand2` and `inv` are a few sites wide, `dfxtp` a bit more. At a 0.46 µm site and a fixed row height they fit in one row with room to spare. `initialize_floorplan` still returns a minimum edge from the 40% target, and at this scale the real area is usually set by the power ring and minimum pin spacing rather than by cell area.

That explains a common beginner puzzle: why a tiny design reports a core far larger than the sum of its cells. In a real design the floorplan is constrained by IO count and macro positions; ours has neither, so the number just means "it fits".

!!! tip "Treat -density as a knob"
    `global_placement -density 0.5` means "drive per-gcell cell occupancy toward 0.5". Raise it and cells pack tighter with smaller HPWL but higher overflow; lower it and the opposite happens. Start around 0.5–0.65 and settle the value with the router's congestion report.

## How placement decides routing difficulty

Placement is not "spreading the cells out"; it settles the routing problem in advance: coordinates fix wirelength, density fixes congestion, and clock positions fix skew.

<figure markdown>
  ![An example: how placement affects routing](../assets/figures/place/place-impact-01-example.webp)
  <figcaption markdown="1">One netlist under three placements, with the half-perimeter metric at the bottom.</figcaption>
</figure>

- A is compact with $HPWL=2$ and almost no expansion, so it routes directly.
- B is spread out with $HPWL=4$, twice A.
- C is packed densely, so wires pour out of one small region ($\text{demand}=12$, $\text{capacity}=4$, congestion ratio $3$) and need several negotiation rounds to push them out — and if pushing fails, rip-up and re-route kicks in.
- The metric at the bottom is $\text{HPWL}(e)=(\max x-\min x)+(\max y-\min y)$; the larger it is, the larger the heuristic $h$ and the more nodes the open set expands.

<figure markdown>
  ![Placement is routing's initial condition](../assets/figures/place/place-impact-02-initial-conditions.webp)
  <figcaption markdown="1">Four causal chains</figcaption>
</figure>

- cell coordinates fix wirelength (HPWL — the more scattered, the larger the search space); packing density fixes congestion hot spots (demand far above capacity where pins cluster); clock placement fixes skew (a displaced clock source eats timing budget through skew, forcing critical wires to steal resources); timing weights fix routing priority (timing-driven placement pulls critical cells together so critical wires route more easily).

- The closing line: good placement means fewer negotiation rounds, less rip-up, easier timing closure.

<figure markdown>
  ![How placement, negotiated congestion, and rip-up interact](../assets/figures/place/place-impact-03-feedback-loop.webp)
  <figcaption markdown="1">All three in one picture</figcaption>
</figure>

- placement provides the initial conditions (coordinates, density, clock positions, timing weights); the routing loop runs two mechanisms on top — negotiated congestion (raise prices, re-route) and rip-up and re-route (free resources immediately) — tallying $over(n)$ and slack each round; and the congestion and timing results can be fed back into a new placement or adjusted net weights, closing the loop.

- All three share one resource accounting.

<figure markdown>
  ![Why the back-end flow is a net, not a line](../assets/figures/flow/flow-02-backend-net.webp)
  <figcaption markdown="1">The back end is not a straight line: each step's solution becomes the next step's constraint, and any failing metric bounces you upstream.</figcaption>
</figure>

- Ten steps: synthesis and DFT (design for test: inserting scan chains and similar structures so the chip can be tested) → floorplan → placement → CTS → routing → PEX (parasitic extraction: geometry turned into RC) → STA → DRC/LVS → power and IR drop (the voltage a supply current loses across the grid's resistance, which lowers local $V_{DD}$ and slows cells down) → signoff.
- Feedback loops: congestion returns to floorplan, bad skew rebuilds the clock tree, IR drop widens the power grid, timing non-convergence revisits constraints.
- Three root causes: local optima are not global ones, every step works on an estimate, and the metrics pull against each other — fixing timing with buffers costs power and area.

## Next

With positions fixed, the clock is still an ideal net: the tool assumes every clock edge arrives everywhere at once. On real silicon the clock is a wire through buffers, so arrival times differ. The next section covers that and the timing analysis built on top of it, in [3.3 Clock Trees and Timing Analysis](cts-sta/01-clock.md).

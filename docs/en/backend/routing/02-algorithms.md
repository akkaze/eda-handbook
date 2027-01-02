---
title: "Routing: algorithms and a first pass"
description: "From maze and pattern routing to rip-up and PathFinder's negotiated cost, the antenna ratio and its two fixes, and one full pass through global_route, detailed_route and check_antennas in OpenROAD."
---

# Routing: algorithms and a first pass

How a tool actually finds paths: the algorithm family, the failures between the two layers, the antenna rule, and one complete command-line pass.

## Algorithms: from maze to negotiation

1. **Maze routing / A\***: treat the routing grid as a graph whose edge weights combine distance and congestion cost, then run A\* (A-star: best-first shortest-path search, ordered by a heuristic estimate of the remaining distance). It always finds a solution if one exists, but serves one net at a time and is slow, so it is mainly a repair tool.
2. **Pattern routing**: pre-enumerate a handful of shapes (L, Z, …) and pick the cheapest. Very fast, solves most nets, and is the workhorse of detailed routing.
3. **Rip-up and reroute**: when a net fails or violates a rule, tear out the affected nets and redo them. The key is the ordering and the cost function — naive versions oscillate forever.
4. **Negotiation-based congestion removal**: the idea behind PathFinder (the classic negotiated-congestion router, which re-prices congested resources round by round). The first iteration lets every net go wherever it likes, overuse included, then raises the cost of overused edges each round so nets yield on their own:

$$c(e)=\bigl(b(e)+h(e)\bigr)\cdot p(e)$$

where $b$ is the base cost (length, layer preference), $h$ is history (accumulated every round an edge is overused, so the router remembers "this spot jams"), and $p$ is the present congestion penalty. As rounds progress, $h$ makes chronically congested edges expensive and nets migrate away.

5. **Multi-layer assignment**: with many layers, first decide which layers a net should mainly use, then route within them, splitting one huge 3-D problem into several 2-D ones.

"Allow violations first, remove them gradually" is the shared philosophy: rather than guarding every rule up front and ending with no solution, let a solution exist and then push it toward legality through cost.

### The cost function: folding DRC into the search

Every algorithm above eventually scores candidate edges. TritonRoute gives each grid edge a three-plus-one cost, so design rules take effect during the search instead of being checked afterwards.

<figure markdown>
  ![TritonRoute: the GCell grid and a three-part cost](../../assets/figures/routing/tritonroute-03-cost.webp)
  <figcaption markdown="1">Metal tracks are discretized into 3D grid nodes, and edge cost is $=\text{base}+\text{DRC}+\text{Shape}+\text{Marker}$.</figcaption>
</figure>

- **Grid**: a GCell (grid cell: the coarse tile routing resources are counted in) spans 15×15 M1 track pitches; a wire crossing a gcell boundary costs 2 boundary pins, and one track demand costs 1 boundary pin.
- **Nodes**: `FlexGridGraph` is a 3D grid with nodes `(xIdx, yIdx, zIdx)` — x / y are track indices and z is the metal layer; planar edges are E/W/N/S, via edges are U/D.
- **Cost**: $\text{edgeCost}=\text{base}+\text{DRC}+\text{Shape}+\text{Marker}$. `DRCCost` bloats existing metal shapes by min-spacing and intersects them with the track grid, `ShapeCost` prevents overlap with already-routed metal, and `MarkerCost` steers the search away from historical violation markers.
- **Pin access**: a physical pin must first land on the grid — `dbMPin` supplies the geometry, `frAccessPoint` supplies "coordinate + metal layer + allowed directions W/E/N/S/U/D", and `FlexGCWorker` then verifies a 2× width planar extension and via `enclosure`; the access-point combination is chosen by dynamic programming to minimize pin violations.
- **A\* and rebuild**: the `wavefront` priority queue holds `pathCost + estimateCost` and the backtrack direction; on backtracking, an equal z becomes a `drPathSeg` planar segment and a different z becomes a `drVia`.
- In one line: DRC rules enter the search as numeric cost instead of being checked afterwards.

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

!!! note "Reference project: RustROAD's router, three loops with three exits"
    [lab-emi/RustEDA](https://github.com/lab-emi/RustEDA) arranges the algorithms above into three nested loops: global routing cuts the canvas into gcells and assigns every net a channel sequence by track, penalising congested regions; detailed routing searches track by track inside a channel and changes layers through vias, sorting violations into open, short and spacing so each is repaired differently, with unroutable nets ripped up and rerouted until the violation count reaches zero and the loop exits; antenna repair is a separate outer loop that walks the metal process order checking $\mathrm{AR}=A_{\text{metal}}/A_{\text{gate}}\le \mathrm{CAR}$ and inserts a diode or jumps layers when exceeded — and since a layer jump can create a fresh spacing violation, that loop has to stay small and hand control back to the previous one.
    All three exit on "cleared", not on "ran N rounds". The documentation reports routing plus antenna repair running 33.7× faster than OpenROAD 26Q4, and in the same breath notes that full-chip detailed routing is not yet signoff-certified — today it is signoff inside each block and assembly at the top through LEF abstracts. When reading numbers like that, the second half of the qualifier usually outlasts the number.

<figure markdown>
  ![Antenna check: geometry, ratio, rule, repair](../../assets/figures/routing/antenna-01-check.webp)
  <figcaption markdown="1">The antenna check looks at charge accumulated during etch, not at circuit function: the longer the metal reaching a gate, the more charge it collects and the likelier the gate oxide ruptures.</figcaption>
</figure>

- The criterion is the antenna ratio $\mathrm{Ratio}=A_{\text{metal}}(M1)/A_{\text{gate}}(\text{poly})$, accumulated layer by layer in process order.
- Over the limit, DRC reports an antenna violation; the fixes are a layer jump (moving the long metal upstairs) or a reverse-biased diode to bleed the charge.
- Re-run the check afterwards — a layer jump itself changes the ratio on every layer it touches.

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

## Next

Algorithms need signals to know where to push: slack, halos and congestion cost are those inputs — [3.4.3 Timing and congestion signals](03-congestion.md).

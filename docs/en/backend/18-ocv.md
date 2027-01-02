---
title: OCV - On-Chip Variation
description: Inside one die at one PVT corner, transistors and wires still spread in delay. OCV books that with a pair of derates for setup and hold, CPPR hands back the double-counted pessimism, and AOCV and POCV are refinements of the same idea.
---

# OCV: On-Chip Variation

OCV (on-chip variation) is the delay spread between transistors and wires at different locations inside one die, at one and the same PVT corner (one set of process, voltage, and temperature conditions), caused by local differences in process, voltage, and temperature.

Its role in STA is unusual: **it is not a physical step but a conservative accounting mechanism**. The tool does not gain a more accurate model, it gets a more pessimistic multiplier — the worst case is booked up front, and the design then has to show what margin is left.

## Why OCV is needed

PVT corners (SS / FF / TT) handle the global shift between die and die, lot and lot: the whole chip slow together, or fast together. Pick the corner correctly and one layer of variation is still uncovered:

| Source | Spatial scale | Consequence |
| --- | --- | --- |
| local lithography error (CD variation, CD being a critical dimension such as line width) | a few neighbouring cells | identical cells no longer have identical delay |
| random dopant fluctuation (Vt mismatch, Vt being the threshold voltage) | a single transistor | threshold voltage and drive strength differ |
| IR drop gradient (the voltage a supply current loses across the grid's resistance) | hundreds of microns | the end far from the power pad sees a lower $V_{DD}$ and runs slower |
| temperature difference between blocks | block level | hot regions deviate from nominal delay |

Without OCV, STA implicitly assumes the launch and capture flip-flops (the one that sends the data out and the one that samples it) are fast together and slow together. That is a bet — a bet that the die is perfectly uniform. OCV converts that bet into a pair of multipliers so the worst combination (launch path slowest, capture path fastest) enters the arithmetic explicitly.

<figure markdown>
  ![Four sources of on-chip variation: CD error, Vt mismatch, IR drop, temperature](../assets/figures/sta/sta-05-why-ocv.webp)
  <figcaption markdown="1">A PVT corner only covers die-to-die and lot-to-lot shift; pick the right corner and one layer of on-chip variation is still uncovered.</figcaption>
</figure>

- Local lithography error (CD variation) spans a few neighbouring cells, so identical cells no longer have identical delay.
- Random dopant fluctuation (Vt mismatch) acts on a single device, changing threshold voltage and drive.
- IR drop ramps across hundreds of microns, so the far end from the pad sees a lower $V_{DD}$ and runs slower; temperature differences shift hot-spot delay away from nominal.
- Without OCV, STA silently assumes launch and capture speed up and slow down together.

## Direction of application: setup and hold are opposite

The same derate (a scaling factor saying how much slower or faster than nominal the delay becomes) is pessimistic in opposite directions for setup and hold:

```text
setup check (data as late as possible, clock as early as possible)
launch clock  × late  derate (slower)
data path     × late  derate (slower)
capture clock × early derate (faster)

hold check (data as early as possible, clock as late as possible)
launch clock  × early derate (faster)
data path     × early derate (faster)
capture clock × late  derate (slower)
```

The reason is the same line as always: setup fears "data arrives too late", hold fears "data moves too fast". So the tool reads one derate configuration and picks opposite extremes depending on the check.

<figure markdown>
  ![Setup and hold take the derate in opposite directions](../assets/figures/sta/sta-06-derate-direction.webp)
  <figcaption markdown="1">The tool reads one derate configuration and picks opposite extremes in the two checks.</figcaption>
</figure>

- Setup: launch clock and data path take late (slower), capture clock takes early (faster) — data as late as possible, clock as early as possible.
- Hold: launch clock and data path take early (faster), capture clock takes late (slower) — exactly the other way round.
- In one line: setup fears data arriving too late, hold fears data moving too fast.

## The formula

$$t_{\text{derated}} = t_{\text{nominal}} \times (1 + \text{derate}_{\text{late}})
\qquad\text{or}\qquad
t_{\text{derated}} = t_{\text{nominal}} \times (1 - \text{derate}_{\text{early}})$$

A typical derate is 3%–10%; the more advanced the process, the larger it gets — narrower wires mean local variation is a bigger share of total delay.

## The PrimeTime form

```tcl
# Apply to both cell and net delay: late direction ×1.1, early direction ×0.9
set_timing_derate -early 0.9 -late 1.1 -cell_delay -net_delay
```

`-early` and `-late` select the "take the fast" and "take the slow" views respectively; `-cell_delay` and `-net_delay` say both cell delay and wire delay get the multiplication. Drop those two switches to derate cells and nets, a clock domain, or a single object separately.

<figure markdown>
  ![The derate formula and the PrimeTime spelling](../assets/figures/sta/sta-07-derate-formula.webp)
  <figcaption markdown="1">The derate multiplies four terms — launch, data, capture, setup — and one command defines both the fast and the slow view.</figcaption>
</figure>

- The formula: $\text{Slack}=(T+\text{capture}-\text{launch})-\text{data}-\text{setup}$.
- `set_timing_derate -early 0.9 -late 1.1 -cell_delay -net_delay`: `-early` is the fast view, `-late` the slow one.
- `-cell_delay` / `-net_delay` say both cell and net delay get scaled; to scope it, issue the command against cells, nets or a clock domain.

## A numerical example

Take a setup path with four components: launch clock arrival 2.0 ns, data path 5.2 ns, capture clock arrival 2.06 ns, setup requirement 0.35 ns. With no derate, the smallest period that works is:

$$T_{\min} = 2.0 + 5.2 - 2.06 + 0.35 = 5.49\ \text{ns}$$

With `-early 0.9 -late 1.1`:

| Component | Nominal (ns) | Derate applied | After (ns) |
| --- | --- | --- | --- |
| launch clock | 2.0 | $\times 1.1$ (late) | 2.2 |
| data path | 5.2 | $\times 1.1$ (late) | 5.72 |
| capture clock | 2.06 | $\times 0.9$ (early) | 1.854 |
| setup requirement | 0.35 | $\times 1.1$ (late) | 0.385 |
| total | 5.49 | — | 6.451 |

In other words, one pair of 10% derates pushes the period from 5.49 ns to 6.451 ns, about +17.5%. In frequency terms, "runs at 182 MHz" becomes "only reaches 155 MHz" — that is the real weight of OCV in a project.

!!! warning "The source slide's coefficients do not agree — do not copy them"
    The original material writes this example as $2.4 + 6.24 - 1.854 + 0.385 = 7.171\ \text{ns}$ and says the period is pushed up by about 31%. That 7.171 ns is computed with **×1.2**: $2.0\times1.2=2.4$ and $5.2\times1.2=6.24$. It does not agree with the `-early 0.9 / -late 1.1` given on the same slide — with 1.1 the launch component is 2.2, not 2.4. Two coefficients are mixed inside one example, and the 31% is then quoted next to the 1.1 setting.

    This page keeps 7.171 ns and 31% but asks you to read them as "computed with ×1.2"; strictly with `-late 1.1` the result is 6.451 ns (+17.5%). In a real project always use the values actually passed to `set_timing_derate` and shown in the signoff report, never the 1.1, 1.2, or 10% from any example.

<figure markdown>
  ![What a pair of 10% derates costs: 5.49 ns becomes 6.451 ns](../assets/figures/sta/sta-08-derate-example.webp)
  <figcaption markdown="1">A pair of 10% derates turns a 5.49 ns path into 6.451 ns and drops 182 MHz to 155 MHz.</figcaption>
</figure>

- The four terms: launch clock 2.0 ns, data path 5.2 ns, capture clock 2.06 ns, setup requirement 0.35 ns — about 6.451 ns once derated.
- That is about +17.5%, not +10%: three terms grow while one shrinks, so the pessimism compounds.
- Computed with `-late 1.1`; the coefficients follow process and the signoff report, so do not treat them as constants.

## CPPR / CRPR: handing back part of the double pessimism

The launch and capture clocks usually share part of the tree — same root, same chain of buffers. That common path cannot be the fastest and the slowest at the same time, yet when derates are applied separately the tool slows it in the late view and speeds it up in the early view, deducting time that should never have been deducted.

CPPR (common path pessimism removal — the Cadence name; Synopsys calls it CRPR) hands that back:

$$\text{credit} = \text{arrival}(\text{common}, \text{late}) - \text{arrival}(\text{common}, \text{early})$$

The corrected slack is the raw slack plus the credit. The credit equals the arrival difference of the shared path between the two derated views: the more the two paths share, and the deeper the tree, the larger the refund.

!!! warning "Without CPPR the report shows false red"
    On the same design, enabling CPPR or not often moves slack by tens of picoseconds — enough to dress a clean path up as a violation. Before reading a signoff report, confirm this: does `report_checks` mention crpr, is it on by default. Chasing a violation that does not exist is the most common beginner overtime.

<figure markdown>
  ![CPPR: the shared path was counted twice, so hand back a credit](../assets/figures/sta/sta-09-cppr-credit.webp)
  <figcaption markdown="1">The clock tree shared by launch and capture cannot be both fastest and slowest, so derating both views charges it twice.</figcaption>
</figure>

- The clock runs along the same wire from the source to the branch point; applying late and early separately double-counts that segment.
- The fix: $\text{slack}_{\text{corrected}}=\text{slack}_{\text{raw}}+\text{credit}$, where the credit is the arrival difference of the common path under the two derates.
- The more the paths share and the deeper the tree, the bigger the credit; a report without CPPR shows false violations.

## Three generations: OCV → AOCV → POCV

Multiplying the whole chip by one derate is far too coarse: a ten-level path and a two-level path get identical treatment, yet the more levels there are, the more their deviations cancel statistically. Two generations of finer models followed.

| Model | Basis | Pessimism | Process node | One-line intuition |
| --- | --- | --- | --- | --- |
| OCV | one global fixed derate (say ±10%) | highest, uniform | 90 nm and above | everyone is a suspect |
| AOCV | look-up by logic depth and physical distance; deeper or farther means a smaller derate | medium | 65–16 nm | tiered treatment |
| POCV / SOCV (parametric / statistical OCV) | each cell's delay modelled as $\mu + n\sigma$, usually $3\sigma$; $\sigma$ comes from the LVF library (Liberty variation format, the library extension that stores a $\sigma$ per cell) | lowest, and statistically meaningful | the signoff default at 16 nm and below | individual profiling |

The AOCV table is two-dimensional: one axis is depth, one is physical distance, and the derate it returns falls as either grows — longer paths have more chances to average out. POCV goes further and treats every arc as a random variable, adding variances along the path:

$$\sigma_{\text{path}} = \sqrt{\sum_i \sigma_i^2},\qquad
t_{\text{path}} = \sum_i \mu_i + n\sqrt{\sum_i \sigma_i^2}$$

Note that $\sigma$ is not summed directly but added in quadrature: independent random deviations partly cancel, so the longer the path the lower the relative pessimism. That is why advanced nodes can afford a model that looks "looser" — it is not relaxation, it is pessimism placed where it belongs.

<figure markdown>
  ![Three generations: pessimism and basis in OCV, AOCV and POCV](../assets/figures/sta/sta-03-ocv-generations.webp)
  <figcaption markdown="1">One derate for the whole chip is too blunt: a ten-level path and a two-level path get the same treatment, while more levels mean random variation cancels out statistically.</figcaption>
</figure>

- OCV: a single global derate (say ±10%), the most pessimistic and the bluntest; the practice for 90 nm and above.
- AOCV: derate looked up from logic depth and physical distance — the deeper and the farther, the smaller the derate; medium pessimism, usual for 65–16 nm.
- POCV / SOCV: each cell's delay is modelled as $\mu\pm n\sigma$ (usually $n=3$, $\sigma$ from an LVF library); the least pessimistic but statistical, and the default for 16 nm and below.
- One-line intuition: everyone is a suspect → graded management → a precise portrait.

## Boundaries against neighbouring concepts

| Concept | What it does | Relation to OCV |
| --- | --- | --- |
| PVT corner (SS / FF / TT) | moves the whole die's delay | corner shift and on-die spread are different things and **both are applied**: OCV is the relative deviation *inside* one corner |
| uncertainty (`set_clock_uncertainty`) | a hand-set fixed number covering jitter (random movement of the clock edge position) and safety margin | OCV comes from derates or a statistical model, uncertainty is typed in by a human; they add up, so leave room in only one of them or you are double-counting |
| signoff STA | runs timing across every corner and mode | OCV ⊂ signoff STA: ordinary STA often uses one corner with a small derate, signoff STA must run MCMM (multi-corner multi-mode: all corners and operating modes analysed together) × OCV/AOCV/POCV in full |

One sentence to close: **OCV does not bring you closer to reality, it makes it harder for you to be optimistic.** It folds "on-die non-uniformity" into a multiplier; AOCV and POCV only tailor that multiplier closer to the shape of the path, and CPPR hands back the portion that was counted twice.

## Next

Every derate lands back inside the slack arithmetic — see how it multiplies into the launch, data, capture, and setup terms in [3.3 Clock Trees and Timing Analysis](cts-sta/01-clock.md); and how these derates are organised with multi-corner, multi-mode reports in signoff is [3.5 Signoff and Handoff](signoff/01-two-stages.md).

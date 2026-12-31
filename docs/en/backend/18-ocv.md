---
title: OCV - On-Chip Variation
description: Inside one die at one PVT corner, transistors and wires still spread in delay. OCV books that with a pair of derates for setup and hold, CPPR hands back the double-counted pessimism, and AOCV and POCV are refinements of the same idea.
---

# OCV: On-Chip Variation

OCV (on-chip variation) is the delay spread between transistors and wires at different locations inside one die, at one and the same PVT corner, caused by local differences in process, voltage, and temperature.

Its role in STA is unusual: **it is not a physical step but a conservative accounting mechanism**. The tool does not gain a more accurate model, it gets a more pessimistic multiplier — the worst case is booked up front, and the design then has to show what margin is left.

## Why OCV is needed

PVT corners (SS / FF / TT) handle the global shift between die and die, lot and lot: the whole chip slow together, or fast together. Pick the corner correctly and one layer of variation is still uncovered:

| Source | Spatial scale | Consequence |
| --- | --- | --- |
| local lithography error (CD variation) | a few neighbouring cells | identical cells no longer have identical delay |
| random dopant fluctuation (Vt mismatch) | a single transistor | threshold voltage and drive strength differ |
| IR drop gradient | hundreds of microns | the end far from the power pad sees a lower $V_{DD}$ and runs slower |
| temperature difference between blocks | block level | hot regions deviate from nominal delay |

Without OCV, STA implicitly assumes the launch and capture flip-flops are fast together and slow together. That is a bet — a bet that the die is perfectly uniform. OCV converts that bet into a pair of multipliers so the worst combination (launch path slowest, capture path fastest) enters the arithmetic explicitly.

## Direction of application: setup and hold are opposite

The same derate is pessimistic in opposite directions for setup and hold:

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

## A numerical example

Take a setup path with four components: launch clock arrival 2.0 ns, data path 5.2 ns, capture clock arrival 2.06 ns, setup requirement 0.35 ns. With no derate, the smallest period that works is:

$$T_{\min} = 2.0 + 5.2 - 2.06 + 0.35 = 5.49\ \text{ns}$$

With `-early 0.9 -late 1.1`:

| Component | Nominal (ns) | Derate applied | After (ns) |
| --- | --- | --- | --- |
| launch clock | 2.0 | ×1.1 (late) | 2.2 |
| data path | 5.2 | ×1.1 (late) | 5.72 |
| capture clock | 2.06 | ×0.9 (early) | 1.854 |
| setup requirement | 0.35 | ×1.1 (late) | 0.385 |
| total | 5.49 | — | 6.451 |

In other words, one pair of 10% derates pushes the period from 5.49 ns to 6.451 ns, about +17.5%. In frequency terms, "runs at 182 MHz" becomes "only reaches 155 MHz" — that is the real weight of OCV in a project.

!!! warning "The source slide's coefficients do not agree — do not copy them"
    The original material writes this example as $2.4 + 6.24 - 1.854 + 0.385 = 7.171\ \text{ns}$ and says the period is pushed up by about 31%. That 7.171 ns is computed with **×1.2**: $2.0\times1.2=2.4$ and $5.2\times1.2=6.24$. It does not agree with the `-early 0.9 / -late 1.1` given on the same slide — with 1.1 the launch component is 2.2, not 2.4. Two coefficients are mixed inside one example, and the 31% is then quoted next to the 1.1 setting.

    This page keeps 7.171 ns and 31% but asks you to read them as "computed with ×1.2"; strictly with `-late 1.1` the result is 6.451 ns (+17.5%). In a real project always use the values actually passed to `set_timing_derate` and shown in the signoff report, never the 1.1, 1.2, or 10% from any example.

## CPPR / CRPR: handing back part of the double pessimism

The launch and capture clocks usually share part of the tree — same root, same chain of buffers. That common path cannot be the fastest and the slowest at the same time, yet when derates are applied separately the tool slows it in the late view and speeds it up in the early view, deducting time that should never have been deducted.

CPPR (common path pessimism removal — the Cadence name; Synopsys calls it CRPR) hands that back:

$$\text{credit} = \text{arrival}(\text{common}, \text{late}) - \text{arrival}(\text{common}, \text{early})$$

The corrected slack is the raw slack plus the credit. The credit equals the arrival difference of the shared path between the two derated views: the more the two paths share, and the deeper the tree, the larger the refund.

!!! warning "Without CPPR the report shows false red"
    On the same design, enabling CPPR or not often moves slack by tens of picoseconds — enough to dress a clean path up as a violation. Before reading a signoff report, confirm this: does `report_checks` mention crpr, is it on by default. Chasing a violation that does not exist is the most common beginner overtime.

## Three generations: OCV → AOCV → POCV

Multiplying the whole chip by one derate is far too coarse: a ten-level path and a two-level path get identical treatment, yet the more levels there are, the more their deviations cancel statistically. Two generations of finer models followed.

| Model | Basis | Pessimism | Process node | One-line intuition |
| --- | --- | --- | --- | --- |
| OCV | one global fixed derate (say ±10%) | highest, uniform | 90 nm and above | everyone is a suspect |
| AOCV | look-up by logic depth and physical distance; deeper or farther means a smaller derate | medium | 65–16 nm | tiered treatment |
| POCV / SOCV | each cell's delay modelled as $\mu + n\sigma$, usually $3\sigma$; $\sigma$ comes from the LVF library | lowest, and statistically meaningful | the signoff default at 16 nm and below | individual profiling |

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
| uncertainty (`set_clock_uncertainty`) | a hand-set fixed number covering jitter and safety margin | OCV comes from derates or a statistical model, uncertainty is typed in by a human; they add up, so leave room in only one of them or you are double-counting |
| signoff STA | runs timing across every corner and mode | OCV ⊂ signoff STA: ordinary STA often uses one corner with a small derate, signoff STA must run MCMM × OCV/AOCV/POCV in full |

One sentence to close: **OCV does not bring you closer to reality, it makes it harder for you to be optimistic.** It folds "on-die non-uniformity" into a multiplier; AOCV and POCV only tailor that multiplier closer to the shape of the path, and CPPR hands back the portion that was counted twice.

## Next

Every derate lands back inside the slack arithmetic — see how it multiplies into the launch, data, capture, and setup terms in [3.3 Clock Trees and Timing Analysis](10-cts-sta.md); and how these derates are organised with multi-corner, multi-mode reports in signoff is [3.5 Signoff and Handoff](12-signoff.md).

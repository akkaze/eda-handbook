---
title: Formal Verification and LEC
description: Prove that a netlist still equals its RTL using a miter and a SAT solver; walk through LEC, the Yosys and eqy commands, SymbiYosys BMC and k-induction, and where formal methods give false counterexamples.
---

# Formal Verification and LEC

This section answers "why should I believe synthesis did not break my circuit". When you finish, you should be able to explain the miter construction, run a Yosys logical equivalence check (LEC), write a minimal `.sby` file, and know when formal methods fail or hand you a bogus counterexample.

## Why LEC exists

Synthesis is not translation, it is **rewriting**: constant propagation deletes whole blocks, common subexpression sharing merges two paths into one, state recoding changes how flip-flops are encoded, and retiming moves a flip-flop across a level of logic. Every step claims "behaviour unchanged", and every step can be wrong — the tool may have a bug, and your script may have the wrong constraint.

Simulation cannot catch these: stimulus covers what you thought of, and synthesis bugs hide in the corners. LEC changes the question from "does one run come out right" to "**does any input exist that makes the two sides differ**". The answer is either "none exists" (proof done) or a concrete counterexample you can debug.

<figure markdown>
  ![gold versus gate](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">The left side is gold (RTL before synthesis), the right side is gate (netlist after synthesis).</figcaption>
</figure>

- LEC proves the two agree on every input sequence — note that the left is a behavioural description while the right is already concrete nand2 / inv / dff cells, with a completely different structure.

## Miter construction and SAT

Tie the same-named inputs of both circuits together, put an XOR on each same-named output, and OR the XOR results into a single output — that structure is called a miter. The circuits are equivalent exactly when $\text{miter}(\vec{x}) = 0$ for every input vector $\vec{x}$; conversely, any $\vec{x}$ with $\text{miter}(\vec{x}) = 1$ is a counterexample.

$$
\text{unsat}\big(\text{miter}(C_{rtl}, C_{net})\big)
\iff \forall \vec{x}:\ \text{miter}(\vec{x}) = 0
\iff C_{rtl} \equiv C_{net}
$$

The left side is the SAT solver's verdict: translate the miter into conjunctive normal form (CNF) and ask "is this formula satisfiable". `unsat` means no input satisfies $\text{miter}(\vec{x}) = 1$, so the circuits are equivalent. This is **complete** — unlike simulation, which walks one path, SAT covers all $2^n$ input combinations in principle.

Sequential circuits need one more layer: equivalence requires matching next states as well as current outputs, and both sides must start from the same initial state. That is why tools first push equivalence level by level (`equiv_simple`) and then finish the remainder by induction (`equiv_induct`).

## Formal equivalence versus simulation

| Dimension | Simulation | Formal equivalence |
| --- | --- | --- |
| Coverage | Only the stimulus you wrote | All input combinations (within given constraints) |
| Verdict | "No bug found" | "No bug exists", or a counterexample |
| Runtime | Linear in cycle count, predictable | Exponential in circuit complexity, may not finish |
| Needs | A testbench and a reference model | Two netlists with matching ports and state |
| Diagnosis | Waveform (sometimes hard to localize) | A concrete input vector or state sequence |
| Good for | Functional and protocol verification | Equivalence across synthesis, optimization, routing |

They are not substitutes: simulation verifies that the design is right, LEC verifies that a rewrite did not change the design. Industrial flows run LEC twice — after synthesis and after routing. Routing only changes geometry, not logic, but nobody signs off on "it should be fine".

## Equivalence checking with Yosys

```bash
# gold.v is the RTL before synthesis, gate.v is the netlist after it; both tops are and_or
yosys -p "read_verilog gold.v; prep -top and_or; design -stash gold; read_verilog gate.v; prep -top and_or; design -stash gate; design -copy-from gold -as gold and_or; design -copy-from gate -as gate and_or; equiv_make gold gate equiv; hierarchy -top equiv; equiv_simple; equiv_induct; equiv_status -assert"
# Expect "Proved N previously unproven $equiv cells" and
# "Found N $equiv cells ... N are proven and 0 are unproven", exit status 0
```

Three details worth remembering:

- `prep` runs `proc`, `opt`, and `flatten` together so both intermediate forms are comparable; `design -stash` saves the current design into a named slot and `design -copy-from` brings it back, so both can live in one design;
- `equiv_make` builds the miter and produces module `equiv`; `equiv_simple` pushes equivalence level by level with SAT, `equiv_induct` handles the rest by induction, and `equiv_status -assert` exits non-zero while anything is unproven;
- `equiv_make` matches internal signals **by name**, so do not strip names with options like `-noattr` during synthesis, or the matching degrades to pure SAT; to sanity-check whether a single pass changed behaviour, use `equiv_opt <pass>`, which runs the pass and compares automatically.

## eqy: the manual flow as a regression report

`eqy` is the official Yosys front end for equivalence checking. It handles partitioning, matching, and reporting: cut a large design into submodules, prove each, and summarize the results in one table. Projects rarely type the command above; they write a config file:

```bash
eqy -f and_or.eqy
# Expect a final "Successfully proved designs equivalent";
# on failure it reports which partition and which output differ
```

An `.eqy` file uses a `[gold]` and a `[gate]` section for the respective `read_verilog` and `prep -top` lines, plus a `[strategy]` section for solver choices (`use sat`, `depth`, `partition`, …). Field names shift between versions, so trust `eqy --help`.

## SymbiYosys and SMT: properties, too

LEC proves "these two circuits are equal". Formal tools can prove something more general: a **property**. The trick is to negate the property and ask "does an execution trace exist in which it fails", then hand that question to a SAT or SMT (satisfiability modulo theories: satisfiability over bit-vectors and integers) solver.

The simplest mode is bounded model checking (BMC): search only the first $k$ cycles.

$$\text{BMC}(k)\ \text{passes} \iff \text{no counterexample of length} \le k \text{ exists}$$

Passing BMC only means "the first $k$ cycles are clean"; cycle $k+1$ can still fail. k-induction closes that gap: prove the base case (no counterexample in the first $k$ cycles), then prove the inductive step (if $k$ consecutive cycles satisfy the property, cycle $k+1$ does too). Both together hold for all lengths — the catch is that the inductive step often cannot be proven.

```ini
# and_or.sby: the smallest runnable config file
[tasks]
prove                # task name; sby creates a directory of that name

[options]
mode prove           # prove = base case + induction; use bmc to only search the first depth cycles
depth 20             # search for counterexamples up to 20 cycles

[engines]
smtbmc               # hand the circuit to an SMT solver (z3 / boolector / yices)

[script]
read -formal and_or_formal.v   # -formal turns on formal mode so assert/assume take effect
prep -top and_or
```

```bash
sby -f and_or.sby
# Expect "DONE (SUCCESS ...)"; on failure sby leaves a counterexample trace (engine_0/trace*.vcd)
# that you can open in gtkwave to see exactly which cycle broke the assertion
```

## A property check

```verilog
// The whole intent of and_or: q on an edge equals the y sampled at the previous edge
ap_q_follows_y: assert property (@(posedge clk) q == $past(y));
// A formal tool turns this into "does an input sequence exist that makes it false in some cycle"
```

In a simulator the assertion is checked only at the moments you actually ran; in a formal tool it is unrolled $k$ times (one copy per cycle) and handed to the solver together with the transition relation. `unsat` means "no counterexample", and in that sense formal assertion checking is a generalization of LEC: a miter compares two circuits, while an assertion can describe an arbitrary temporal property.

## When LEC fails

1. Separate **real inequivalence** from **bad matching**: `equiv_status` lists the unproven signal names, and if those names are internal signals the synthesizer invented, the problem is `equiv_make`'s matching, not the logic;
2. Run `equiv_simple -seq 1` first to look for a counterexample in a tiny window; it localizes the failing level far better than jumping straight to full induction;
3. Shrink the scope to one submodule — `eqy` partitioning does exactly this and also keeps a single huge miter from exhausting memory;
4. If the trace shows reset never released or clocks out of sync, go back to the warning above: blame the constraints first.

## Limitations

| Limitation | Symptom | Mitigation |
| --- | --- | --- |
| State space explosion | A large core runs for days with no answer | Partition (eqy), match structure first, split properties |
| Initial state assumptions | Different reset sequences give a bogus counterexample | Model reset explicitly; use induction from "any equivalent state" |
| Black boxes and memories | The SRAM models differ between sides | Black-box both sides identically and align ports and read/write timing |
| Missing constraints | Inputs real hardware never produces create a counterexample | Write environmental constraints as `assume` before proving |
| Lost names | `equiv_make` cannot match signals and degrades to pure SAT | Preserve hierarchy names during synthesis, or use `equiv_struct` |

!!! warning "Blame the constraints before the design"
    A formal counterexample is **real** — inside the input space the tool assumed. If the trace shows reset never released, clocks out of sync, or X read from an SRAM, check your `assume`s and initial state before touching the RTL. The most common source of false positives is a missing constraint, not a solver bug.

That completes "RTL to netlist": the code is right (2.1), the simulation runs (2.2), synthesis produces cells (2.3), and the rewrite is proven equivalent (2.4). Next the netlist has to reach silicon, starting from [3.1 Libraries, Standard Cells, and PDKs](../backend/08-libs-pdk.md).

---
title: Simulation and Verification
description: Simulation and synthesis read the same code under two different semantics; build a runnable testbench, run it under iverilog and Verilator, and see why simulation cannot prove correctness.
---

# Simulation and Verification

This section answers "did what I wrote actually behave correctly". When you finish, you should be able to write a testbench with clock, reset, stimulus, and checking from scratch, run it under both iverilog and Verilator, and explain why passing simulation is necessary but not sufficient.

## One piece of code, two semantics

A synthesizer reads an `always` block as hardware: `posedge clk` is a flip-flop, `if` is a mux, and the whole module exists at once. A simulator reads it as software: there is an event queue, statements execute in time order, and `#10` really waits ten time units.

The intersection of those two semantics is the synthesizable subset. That also explains why "simulation passes" cannot guarantee "synthesis passes": `$display`, `initial`, and `#delay` all have well-defined meaning for a simulator and are simply things a synthesizer must ignore. Conversely, the latch warning a synthesizer emits is invisible in simulation, because a simulator never needs to build a component that "holds".

<figure markdown>
  ![One piece of code, two semantics](../assets/figures/sim/sim-02-two-semantics.webp)
  <figcaption markdown="1">The same line, `always @(posedge clk) if (sel) q <= d;`: on the left it is read as a flip-flop plus a mux, on the right as one assignment run in time order on an event queue.</figcaption>
</figure>

## The anatomy of a testbench

A testbench is not hardware; it is ordinary software that generates a clock, applies stimulus, observes outputs, and dumps waveforms. Five parts, none optional:

1. **Clock**: `always #5 clk = ~clk;` gives a 10 ns period;
2. **Reset**: drive it low then release, so registers start from a known value (`and_or` has no reset pin, so this step is omitted here);
3. **Stimulus**: change inputs *after* the clock edge to avoid races with sampling;
4. **Observation and printing**: `$display` prints time and key signals so a script can decide PASS or FAIL;
5. **Teardown**: `$dumpfile` / `$dumpvars` write the waveform and `$finish` stops the run — without it `vvp` keeps going forever.

<figure markdown>
  ![The five parts of a testbench](../assets/figures/sim/sim-01-testbench-parts.webp)
  <figcaption markdown="1">Clock, reset, stimulus, observation, teardown: each part has one job, and dropping any of them leaves you with a log that ran but says nothing.</figcaption>
</figure>

```verilog
`timescale 1ns / 1ps
module tb_and_or;
    reg  a, b, c, d, clk;
    wire q;

    and_or dut (.a(a), .b(b), .c(c), .d(d), .clk(clk), .q(q));

    initial clk = 1'b0;
    always #5 clk = ~clk;               // 10 ns period

    integer errors = 0;
    // Print once per rising edge: y is combinational, q is the pre-edge value
    always @(posedge clk)
        $display("t=%0t a=%b b=%b c=%b d=%b y=%b q=%b", $time, a, b, c, d, dut.y, q);

    // The smallest possible scoreboard: expected versus actual
    task automatic check(input expected);
        if (dut.y !== expected) begin
            errors = errors + 1;
            $display("FAIL t=%0t y=%b expected %b", $time, dut.y, expected);
        end
    endtask

    initial begin
        $dumpfile("dump.vcd");          // waveform file name
        $dumpvars(0, tb_and_or);        // 0 = dump every level recursively
        {a, b, c, d} = 4'b0000;

        @(negedge clk); a = 1; b = 1; c = 0; d = 0; #1 check(1'b1);  // a & b = 1
        @(negedge clk); a = 0; b = 1; c = 0; d = 0; #1 check(1'b0);  // both terms 0
        @(negedge clk); a = 0; b = 0; c = 1; d = 1; #1 check(1'b0);  // ~c = 0
        @(negedge clk); a = 1; b = 1; c = 1; d = 1; #1 check(1'b1);  // still a & b = 1
        @(negedge clk) begin
            if (errors == 0) $display("PASS");
            else             $display("FAIL: %0d error(s)", errors);
        end
        $finish;                        // without this, vvp runs forever
    end
endmodule

```

## Running it
```bash
# Compile and run: iverilog compiles, vvp is its runtime
iverilog -g2012 -o sim.out tb_and_or.v and_or.v && vvp sim.out
# Expect five "t=... y=... q=..." lines, then "PASS"; a FAIL line means the logic is wrong

# Look at waveforms: gtkwave is a GUI program and needs a display
# Under WSL you need an X server (or WSLg); otherwise copy dump.vcd to Windows
gtkwave dump.vcd

# Static checking only: no waveform, no stimulus, just suspicious code shapes
verilator --lint-only -Wall and_or.v
# Expect zero warnings; WIDTH means a width mismatch, LATCH means the previous section

```

The difference between lint and simulation is worth stating plainly: lint looks at the *shape* of the code at compile time (widths, undriven and unused signals, combinational loops). It needs no stimulus and says nothing about functional correctness. It is the best return on effort available and belongs in every commit hook. Simulation looks at values at *runtime*: it verifies function, but only the part you wrote stimulus for.

## Verilator's compiled simulation

Verilator does not interpret. It translates your Verilog into C++, then compiles that into an executable. The flow is Verilog → C++ model → executable → runtime and waveform. The upside is one to two orders of magnitude in speed; the cost is a recompile after every edit, plus explicit flags for non-synthesizable constructs.
```bash
# --binary makes Verilator generate and build the C++ harness itself (needs 5.0+)
# --timing enables #delay and initial blocks, without it the #5 in the testbench does nothing
# --trace   is what makes $dumpvars produce a waveform; otherwise you get "$dumpvar ignored"
verilator --binary --timing --trace -j 0 -Wall tb_and_or.v and_or.v -o sim_veri
./obj_dir/sim_veri
# Expect the same PASS / FAIL verdict as the vvp run, but much faster; waveform in dump.vcd

```

Large projects do not write testbenches in Verilog at all. They write a C++ harness (a driver program that calls eval once per cycle and reads or writes the DUT's ports directly): `#include "Vand_or.h"`, call `dut->eval()` once per cycle, and read or write `dut->a` and `dut->q` directly. That is the path open-source CPU projects (XiangShan, Vortex) take, and it is why Verilator scales where event-driven simulators do not.

## Methods at a glance

Each method covers one slice, and none replaces another:

<figure markdown>
  ![Methods at a glance](../assets/figures/sim/sim-03-verify-methods.webp)
  <figcaption markdown="1">What each of the four methods finds and what it misses; coverage counts what happened, so judging right or wrong still needs a scoreboard or assertions.</figcaption>
</figure>

| Method | How it works | Finds | Misses |
| --- | --- | --- | --- |
| Directed tests | Hand-written stimulus for typical scenarios | Functional bugs in scenarios you thought of | Combinations you did not think of |
| Random stimulus + scoreboard | Random inputs, a reference model computes expected values, compare against the DUT (device under test) | Deep combinations, corner cases, dead states | Bugs in the reference model; regions never sampled |
| Assertions (SVA) | Design intent written as temporal properties, checked continuously | The exact *moment* a protocol or timing contract breaks | Intent that was never written down |
| Coverage | Line, toggle, and functional coverage statistics | The parts you have not exercised yet | Everything; 100% coverage is not correctness |

Coverage earns its keep by *disproving* "I tested enough": if input `c` never toggled, you have grounds to distrust your stimulus. But coverage counts what happened, not whether it was right, so it must be paired with a scoreboard or assertions.

## Assertions: intent as a checkable property
```verilog
// The entire intent of and_or: q on an edge equals the y sampled at the previous edge
ap_q_follows_y: assert property (@(posedge clk) q == $past(y));
// On failure the tool prints "Assertion failed" with the time and the source line

```

`assert property` requires simulator or formal support: Icarus and Verilator each implement a subset of SVA, commercial simulators are the most complete, and SymbiYosys can treat the property as a mathematical claim to prove. If your version rejects the syntax, read the snippet as documentation; it does not affect the rest of the section.

!!! tip "Keep stimulus away from the sampling edge"
    The testbench above changes inputs on `negedge clk` precisely to avoid racing the rising edge. If stimulus also changed on `posedge clk` with blocking assignments, execution order would depend on the simulator's event queue, and you would get the classic "same code, different results in a different simulator" accident. It is also the most common source of false failures in `$past` assertions.

## Why simulation cannot prove correctness

With $n$ input bits and $m$ bits of state, the space to check is on the order of $2^{n+m}$, while one simulation run walks a single path.

$$\text{fraction covered by simulation} = \frac{\text{input sequences executed}}{2^{n+m}} \approx 0$$

Three concrete reasons: **finite sampling** — you ran the few hundred cycles you wrote; **stimulus bias** — even random stimulus follows a distribution you chose, and corner values rarely come up; **direction of the conclusion** — simulation produces "no bug found", never "no bug exists".

<figure markdown>
  ![Why simulation cannot prove correctness](../assets/figures/sim/sim-04-why-sim-cannot-prove.webp)
  <figcaption markdown="1">One path walked out of $2^{n+m}$ combinations, so the verdict can only be "no bug found".</figcaption>
</figure>

To get the latter you must change method and prove that two circuits agree for all inputs.

<figure markdown>
  ![The two objects of simulation](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">One netlist, two simulation targets.</figcaption>
</figure>

- Left: RTL simulation — iverilog / Verilator read the `.v` directly.
- Right: gate-level simulation needs behavioural models of the standard cells (the `.v` files shipped with `sky130_fd_sc_hd`), or the simulator has no idea what `nand2_1` is.

<figure markdown>
  ![Timing simulation: putting cell delays back into the netlist](../assets/figures/netlist/netlist-03-timing-sim.webp)
  <figcaption markdown="1">The gate-level netlist carries no delay; a timing simulation adds each cell's delay event by event and reads the setup margin for this stimulus off the waveform.</figcaption>
</figure>

- Every transition schedules a new instant from a delay such as `INV_X1 0.08 ns` or `NAND2_X1 0.12 ns`, and pushes it onto the event queue.
- The propagation delay measured on the waveform, against the next clock edge, is the slack under this stimulus.
- It only covers the timing of this particular stimulus; exhausting all paths is STA's job.

Gate-level simulation exists to confirm that synthesis changed nothing and that timing holds once it is annotated, but it runs one to two orders of magnitude slower than RTL simulation and cannot afford long stimulus. Industry splits the work: RTL simulation for function, formal equivalence checking to prove synthesis preserved it, static timing analysis for timing. None of the three replaces the others.

Next, [2.4 Formal Verification and LEC](07-formal.md) turns "no bug exists" into an executable proof.

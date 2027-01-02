---
title: "Lab 2: Read Timing, Fix Violations"
description: Read the Lab 1 netlist with OpenSTA, map arrival, required, and slack onto the timing diagram, then squeeze the period to 1 ns and fix the violation three ways.
---

# Lab 2: Read Timing, Fix Violations

At the end of Lab 1 you had a netlist and a layout, but no number telling you how fast it runs. This lab fills that gap: use OpenSTA (an open-source static timing analyser) for gate-level static timing analysis (STA), map each line of the report back onto the timing-path diagram, then deliberately create a violation and fix it by hand.

<figure markdown>
  ![A timing path](../assets/figures/fig-sta-path.svg)
  <figcaption markdown="1">Startpoint and Endpoint in the report are FF1 and FF2 in this figure; arrival, required, and slack are all annotated on it.</figcaption>
</figure>

## 1. Prerequisites

Lab 2 consumes Lab 1's artifacts. Go back to that directory and check:

```bash
cd ~/eda/labs/and_or
ls netlist.v constraints.sdc   # expect: both files present
# if Lab 1 also ran ORFS there may be a parasitics file; it is optional, see below
find . -name '*.spef' -o -name '*.sdf' | head
```

**What if Lab 1's artifacts are gone?** Gate-level STA needs only three things: a gate-level netlist, a Liberty (cell timing and power) library, and SDC constraints. One Yosys command regenerates the netlist (step 3 of Lab 1), so the script below always runs standalone. The one difference is that **without SPEF (standard parasitic exchange format, the parasitic RC file) the wire delay is zero**, which makes the result optimistic — on real silicon a meaningful share of delay is spent on wires.

## 2. The constraint file

Complete the constraints first. Lab 1's SDC only had a clock; add input and output delays, or paths starting at `a`/`b`/`c`/`d` have no launch time at all and no setup check is performed on them:

```tcl
# constraints.sdc
create_clock -name clk -period 10 [get_ports clk]
set_input_delay  1.0 -clock clk [get_ports {a b c d}]
set_output_delay 1.0 -clock clk [get_ports q]
```

## 3. The STA script

```tcl
# sta.tcl -- gate-level static timing analysis
set REF "$::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd"
read_liberty "$REF/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"   ;# for the slow corner use the ss_ library
read_verilog netlist.v
link_design and_or                    ;# build the design first so get_ports can resolve
read_sdc constraints.sdc
# read_spef and_or.spef               ;# uncomment if you have parasitics; otherwise wire delay is 0

report_checks -path_delay max -digits 3    ;# setup: the worst path
report_checks -path_delay min -digits 3    ;# hold: the shortest path
report_wns                                  ;# worst negative slack
report_tns                                  ;# sum of slack over all violating paths
report_check_types -violators               ;# fanout, transition, capacitance rule violations
```

Run it:

```bash
sta -no_init -exit sta.tcl
# expect: a path report starting with Startpoint / Endpoint / Path Group,
#         then wns and tns numbers, then design-rule checks (empty when there are none)
# if report_checks prints No paths found, the SDC has no set_input_delay (see the previous section)
```

## 4. Reading the report as quantities on the figure

A path report looks like this (numbers are illustrative and change with library, tool version, and corner):

```text
Startpoint: a (input port clocked by clk)
Endpoint: q (rising edge-triggered flip-flop clocked by clk)
Path Group: clk
Path Type: max

  Delay    Time   Description
---------------------------------------------------------
   0.00    0.00   clock clk (rise edge)
   1.00    1.00   input external delay
   0.00    1.00 v a (in)
   0.02    1.02 v _0_/A (sky130_fd_sc_hd__nand2_1)
   0.05    1.07 v _0_/Y (sky130_fd_sc_hd__nand2_1)
   0.03    1.10 v _1_/Y (sky130_fd_sc_hd__nand2_1)
   0.03    1.13 v _2_/Y (sky130_fd_sc_hd__nand2_1)
   0.00    1.13 v q/D (sky130_fd_sc_hd__dfxtp_1)
           1.13   data arrival time

  10.00   10.00   clock clk (rise edge)
   0.00   10.00   clock network delay (ideal)
  -0.04    9.96   library setup time
           9.96   data required time
---------------------------------------------------------
           9.96   data required time
          -1.13   data arrival time
---------------------------------------------------------
           8.83   slack (MET)
```

Against `fig-sta-path.svg`, the four quantities line up one to one:

- `Startpoint` is FF1 on the left of the figure (here the input port `a`) and `Endpoint` is FF2 on the right; `Path Group` says which clock domain the path belongs to;
- $\text{data arrival time} = T_{\text{clk2q}} + T_{\text{logic}}$, how long the data took to travel from start to end;
- $\text{data required time} = T_{\text{period}} + T_{\text{skew}} - T_{\text{setup}}$, the latest the data is allowed to arrive;
- $\text{slack} = \text{required} - \text{arrival}$; non-negative passes, and the parentheses say `MET` or `VIOLATED`.

<figure markdown>
  ![Setup and hold](../assets/figures/fig-setup-hold.svg)
  <figcaption markdown="1">`library setup time` and `library hold time` in the report are exactly the widths of the red and blue windows in this waveform.</figcaption>
</figure>

`report_checks -path_delay min` produces the same structure but checks the opposite failure: data arriving too early. Data must not change before the hold window after the clock edge has closed.

## 5. Creating a violation

Squeezing the period from 10 ns to 1 ns asks the data to cover in 1 ns what just took 1.13 ns:

```bash
# change -period 10 to 1 in constraints.sdc, then rerun
sed -i 's/-period [0-9.]*/-period 1/' constraints.sdc
sta -no_init -exit sta.tcl
# expect: the same path now reports a negative slack such as slack (VIOLATED) -0.x;
#         wns prints the same negative number, and tns is negative as well
#         (with a single violating path, tns equals wns)
```

Note that `tns` (total negative slack) equals `wns` (worst negative slack) when only one path violates; with many paths, tns measures "how much time has to be recovered in total" and tracks the repair effort better.

| Report field | Meaning on the figure | How to fix |
| --- | --- | --- |
| `Startpoint` / `Endpoint` | Launch FF and capture FF on the figure | First confirm the path is real; exclude false paths |
| `data arrival time` | $T_{\text{clk2q}} + T_{\text{logic}}$ | Fewer logic levels (pipelining), stronger cells, shorter wires |
| `data required time` | $T_{\text{period}} + T_{\text{skew}} - T_{\text{setup}}$ | Longer period (lower frequency), less skew, cells with smaller setup |
| `library setup time` | The red window $T_{\text{setup}}$ | Cells with smaller setup time (usually larger area) |
| `library hold time` | The blue window $T_{\text{hold}}$ | Delay cells or buffers, to push the data later |
| `slack (VIOLATED)` | $\text{required} - \text{arrival} < 0$ | Check whether the constraint is real before touching the design |

## 6. Three ways to fix it

**Fix 1: lower the frequency.** The cheapest and most often forgotten — if the requirement was 20 MHz all along, a 1 ns constraint is the bug, not the design:

```bash
sed -i 's/-period [0-9.]*/-period 50/' constraints.sdc   # 20 MHz
sta -no_init -exit sta.tcl
# expect: the same path reports positive slack again (a longer period gives a larger required time)
```

**Fix 2: insert a register (pipeline).** Cut the combinational cloud into two stages, each registered, at the cost of one extra cycle of latency:

```verilog
// and_or_pipe.v -- two pipeline stages: stage 1 builds the product terms, stage 2 ORs them
module and_or_pipe (
    input  wire a, b, c, d, clk,
    output reg  q
);
    reg t1_r, t2_r;
    always @(posedge clk) begin
        t1_r <= a & b;          // stage 1: one AND plus a flip-flop
        t2_r <= ~c & d;         //          one AND (with inversion) plus a flip-flop
        q    <= t1_r | t2_r;    // stage 2: one OR plus a flip-flop
    end
endmodule
```

Each stage now holds one or two gates, so $T_{\text{logic}}$ drops sharply; the price is that `q` trails the inputs by two clock cycles, which you must confirm is acceptable functionally.

**Fix 3: stronger cells and buffers.** When the bottleneck is wire delay or excessive fanout, resizing beats rearchitecting. This happens in OpenROAD — `sta` only reads:

```tcl
# in OpenROAD's lab.tcl, after placement and before CTS
set_max_fanout 4 [current_design]
set_max_transition 0.3 [current_design]
estimate_parasitics -placement     ;# repair needs parasitics
repair_design                      ;# inserts buffers, picks stronger drivers
repair_timing -setup -setup_margin 0.2
```

## 7. Why hold violations are a separate story

Setup violations depend on frequency; hold violations **do not**: data arriving too early has nothing to do with how fast the clock runs, so **lowering the frequency never fixes hold**. Hold shows up at the fast corner (transistors fast, delays small, data overshoots more easily), so you check it with the `ff_` library:

```bash
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/ | grep -E '__(tt|ff|ss)_'
# expect: tt / ff / ss libraries; names shift with the open_pdks version
# point read_liberty in sta.tcl at the ff_ library and look at the hold report again
sta -no_init -exit sta.tcl
# expect: in the Path Type min report, data required time is set by hold
```

The fix for hold is to push the data later: insert delay cells or buffers.

```tcl
# illustrative OpenROAD hold repair (options change with version, check help repair_timing first)
repair_timing -hold -hold_margin 0.1
```

## 8. Three periods in one loop

Parameterize the period and the trend of WNS becomes visible at a glance:

```tcl
# run.tcl -- period comes from the environment, everything else as in sta.tcl
set REF "$::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd"
read_liberty "$REF/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
read_verilog netlist.v
link_design and_or
create_clock -name clk -period $::env(PERIOD) [get_ports clk]
set_input_delay  1.0 -clock clk [get_ports {a b c d}]
set_output_delay 1.0 -clock clk [get_ports q]
report_wns
```

```bash
. ~/eda/env.sh          # make sure PDK_ROOT is set; run.tcl builds the library path from it
for T in 1 2 10; do
  printf 'period %-3s -> ' "${T}ns"
  PERIOD=$T sta -no_init -exit run.tcl | grep -i wns | head -1
done
# expect: three lines; the smaller the period the smaller the WNS, and the 1 ns line is negative.
# exact numbers move with tool version, library version, and whether a SPEF was read --
# never use this handbook's numbers as a reference
```

!!! tip "Negative slack does not mean a broken chip"
    Negative slack only says "the given constraints are not met". In real projects the three most common causes are: a wrong constraint (the period really was meant to be 1 ns?), a false path (clock-domain crossing, static configuration registers), and finally a design that genuinely needs work. So the order is always **check the SDC, then read the critical path, then change the design**. Doing it the other way round usually optimizes a path that never needed optimizing.

## Next

Any field in a timing report you cannot parse is defined in the [concept manual](../concepts/01-design.md) (slack, CPPR, Tsetup/Thold are all there). To shore up the theory, read [3.3 Clock trees and timing analysis](../backend/cts-sta/01-clock.md), which explains where skew comes from and why CTS improves setup.

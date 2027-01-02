---
title: "Lab 1: Four Lines of RTL to GDS"
description: Create the project, simulate with iverilog, synthesize to sky130 with Yosys, place and route with OpenROAD, export a GDSII, and verify every checkpoint in KLayout.
---

# Lab 1: Four Lines of RTL to GDS

This is the first complete lab in the handbook. The goal is small and hard-edged: take the four-line `and_or` from RTL (register transfer level) all the way to GDSII (the layout geometry exchange format), leaving an artifact you can see in the filesystem at every step. When you finish you own a netlist, a DEF (design exchange format, the physical database after place and route), and a layout generated on your own machine, and Lab 2 will build directly on them.

<figure markdown>
  ![RTL to netlist](../assets/figures/fig-rtl-to-netlist.svg)
  <figcaption markdown="1">This lab walks the line in the figure: four lines of RTL become five standard cells, which become a small rectangle of layout.</figcaption>
</figure>

## Checkpoint table

| Step | Command | Expected artifact |
| --- | --- | --- |
| 1 Create the project | `mkdir -p ~/eda/labs/and_or` | `and_or.v`, `tb_and_or.v` |
| 2 Simulate | `iverilog` + `vvp sim.out` | `sim.out`, `and_or.vcd` |
| 3 Synthesize | `yosys -p "..."` | `netlist.v` (5 cells) |
| 4 Place and route | `openroad lab.tcl` | `and_or.def`, `and_or.db`, `drc.rpt` |
| 5 Export the layout | `write_gds` + KLayout | `and_or.gds` |

The whole chain takes seconds to a minute depending on the machine. **Do not skip steps**: skip simulation and you may route a miswired circuit; skip `dfflibmap` and you will be stuck at `link_design`.

## Step 1: create the directory and two files

```bash
mkdir -p ~/eda/labs/and_or && cd ~/eda/labs/and_or
. ~/eda/env.sh      # the env file from 5.1; otherwise source oss-cad-suite/environment manually
pwd                 # expect: /home/<you>/eda/labs/and_or
```

The design file (shared by the whole handbook, copy it verbatim):

```verilog
// and_or.v
module and_or (
    input  wire a, b, c, d, clk,
    output reg  q
);
    wire y = (a & b) | (~c & d);
    always @(posedge clk) q <= y;
endmodule
```

The testbench applies all 16 input combinations, one per clock period.

```verilog
// tb_and_or.v
`timescale 1ns / 1ps

module tb_and_or;
    reg  a, b, c, d, clk;
    wire q;
    integer i;

    and_or dut (.a(a), .b(b), .c(c), .d(d), .clk(clk), .q(q));

    initial begin
        $dumpfile("and_or.vcd");      // waveform file, open it later with gtkwave
        $dumpvars(0, tb_and_or);
    end

    initial clk = 0;
    always #5 clk = ~clk;             // 10 ns period

    initial begin
        $monitor("t=%0t  a b c d = %b%b%b%b  y = %b  q = %b",
                 $time, a, b, c, d, dut.y, q);
        for (i = 0; i < 16; i = i + 1) begin
            {a, b, c, d} = i[3:0];
            #10;                      // hold each combination for one full period
        end
        $finish;
    end
endmodule
```

## Step 2: simulate, confirm the logic first

```bash
iverilog -o sim.out and_or.v tb_and_or.v
# expect: no output at all. Output usually means a syntax error or a wrong module name

vvp sim.out
# expect: a dozen $monitor lines like these (values are illustrative, timing depends on your clock)
#   t=0    a b c d = 0000  y = 0  q = x
#   t=10   a b c d = 0001  y = 1  q = 0
#   ...
#   t=150  a b c d = 1111  y = 1  q = 1
# watch two things: y is combinational, so it follows the inputs immediately;
#                   q only updates on the rising clock edge, so it always lags y by half a cycle
```

For waveforms run `gtkwave and_or.vcd` (needs WSLg or an X server). Simulation is the cheapest step in the flow, and every later tool only promises "equivalent to this RTL", not "what you actually meant".

## Step 3: synthesize to sky130 with Yosys

Synthesis does two things that are easy to confuse: first build the logic from generic cells (`synth`), then map those generic cells onto real library cells (`dfflibmap` + `abc`). **Plenty of people forget `dfflibmap`**, end up with `$_DFF_P_` in the netlist, and watch the back end choke on it.

```bash
export LIB=$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
ls $LIB     # expect: the full path printed; No such file means PDK_ROOT points somewhere wrong

yosys -p "
  read_liberty -lib $LIB;
  read_verilog and_or.v;
  synth -top and_or;
  dfflibmap -liberty $LIB;
  abc -liberty $LIB;
  clean;
  stat;
  write_verilog -noattr netlist.v
"
# expect: stat reports 5 cells in total, roughly
#   sky130_fd_sc_hd__nand2_1   3
#   sky130_fd_sc_hd__inv_1     1
#   sky130_fd_sc_hd__dfxtp_1   1
# the exact gate types can shift with the library version and abc's cover (a compound gate is possible);
# a total around 5 is the right answer
```

Three options matter: `read_liberty -lib` tells Yosys which cells exist; `dfflibmap` maps flip-flops onto `dfxtp` (positive-edge D flip-flop with clock); `abc -liberty` maps the combinational logic. `write_verilog -noattr` drops attribute lines, which keeps the netlist clean and the back end happy.

## Step 4: place and route with OpenROAD

First a minimal timing constraint (an SDC file, Synopsys design constraints) containing only the clock:

```tcl
# constraints.sdc
create_clock -name clk -period 10 [get_ports clk]
```

Then the OpenROAD script. This is the smallest executable skeleton, and every line corresponds to one stage of the back end:

```tcl
# lab.tcl -- minimal OpenROAD script from gate-level netlist to GDS
set REF "$::env(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd"
set LIB "$REF/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"

read_lef $REF/lef/sky130_fd_sc_hd__nom.tlef    ;# technology LEF: layers, vias, routing rules
read_lef $REF/lef/sky130_fd_sc_hd.lef          ;# cell LEF: outline and pin locations of each cell
read_liberty $LIB                              ;# timing and power models
read_verilog netlist.v
link_design and_or                             ;# bind netlist instances to LEF/Liberty cells

initialize_floorplan -utilization 30 -aspect_ratio 1 -core_space 2 -site unithd
make_tracks -x_pitch 0.46 -y_pitch 0.34 -x_offset 0.23 -y_offset 0.17
place_pins -hor_layers met3 -ver_layers met2
read_sdc constraints.sdc                       ;# without a clock, CTS later has nothing to do

global_placement -density 0.4                  ;# analytical global placement
detailed_placement                             ;# snap to rows and sites, remove overlaps
set_wire_rc -signal -layer met2                ;# give timing estimation a rough RC
set_wire_rc -clock  -layer met3
clock_tree_synthesis -buf_list {sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_8} \
                     -root_buf sky130_fd_sc_hd__clkbuf_8
global_route                                   ;# decide roughly which layer and which channel
detailed_route -output_drc drc.rpt \
               -bottom_routing_layer met1 -top_routing_layer met5

write_def and_or.def                           ;# text record of placement and routing
write_db  and_or.db                            ;# OpenROAD's own database, for reopening later
write_gds and_or.gds                           ;# the layout
puts "DONE: and_or.def / and_or.db / and_or.gds"
```

Run it:

```bash
openroad lab.tcl
# expect: log sections for floorplan, placement, CTS, global route, detailed route,
#         then a final DONE: and_or.def / and_or.db / and_or.gds
# if detailed_route reports unrouted nets or DRCs, first check that place_pins actually placed the pins
```

The two `make_tracks` pitches and offsets come from the PDK's technology LEF (met1 is 0.34/0.17 and met2 is 0.46/0.23 in sky130); transcribing them by hand drifts from the PDK version, so the safest move is to copy the `make_tracks` script of the matching ORFS platform.

Do not feel like writing Tcl (the scripting language embedded in the tools)? ORFS already wraps the whole chain in `make`:

```bash
# first prepare designs/sky130hd/and_or/{config.mk,constraint.sdc} and designs/src/and_or/and_or.v
# the key lines in config.mk: DESIGN_NAME / PLATFORM=sky130hd / VERILOG_FILES / SDC_FILE, the rest defaults
cd ~/eda/designs/OpenROAD-flow-scripts
make DESIGN_CONFIG=./designs/sky130hd/and_or/config.mk
# expect: synth/floorplan/place/cts/route/finish stages, results under ./results/sky130hd/and_or/base/
```

## Step 5: open the layout

```bash
klayout and_or.gds
# expect: KLayout opens a tiny layout with a die boundary and a few standard-cell rows
# visibility: the routing layers met1 / met2 / via are in the file, tick them to see wires;
# an empty view is almost always a layer that is not ticked, or an empty file
```

One thing must be said clearly: `write_gds` writes **this design's own geometry** — routing metal, vias, and the placement of cell instances. Device layers such as `nwell`, `poly`, and `diff` belong to the standard cells' own GDS; to see them you must merge `sky130_fd_sc_hd` cell GDS in, which is exactly what ORFS's `make gds` (a merge script for KLayout, the open-source layout viewer and editor) does.

```bash
# ORFS route: merge the cell GDS first, then open
cd ~/eda/designs/OpenROAD-flow-scripts
make gds DESIGN_CONFIG=./designs/sky130hd/and_or/config.mk
make gui_final DESIGN_CONFIG=./designs/sky130hd/and_or/config.mk
# expect: gui_final opens the merged layout in KLayout with full cell internals visible
```

## Step 6: verify the checkpoints

```bash
# 1) the netlist should contain exactly 5 cell instances
grep -cE '^\s+sky130_fd_sc_hd__' netlist.v      # expect: 5
# 2) the DEF should have a COMPONENTS section (one instance per cell)
grep -n '^COMPONENTS' and_or.def                # expect: the COMPONENTS line and a count
grep -c '^ *- ' and_or.def                      # expect: the same order of magnitude as the cell count
# 3) all files exist and are not empty
ls -lh netlist.v and_or.def and_or.db and_or.gds
# expect: all four exist; a .gds of a few KB to tens of KB is normal -- five cells is all there is
```

If the netlist count is 0, synthesis did not flatten the module: check that the `-top and_or` name matches the module. If the DEF has no `COMPONENTS`, the run already failed before `link_design` or `place_pins`.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Error: cannot open liberty file` | `$LIB` path typo, or `PDK_ROOT` not exported | Check both ways with `echo $PDK_ROOT` and `ls $LIB`, and mind the `sky130A` level |
| `link_design` reports undefined module `$_DFF_P_` | `dfflibmap` was skipped | Add `dfflibmap -liberty $LIB` before `abc` and resynthesize |
| `link_design` reports undefined module `and_or` | Wrong top module name (the first module in the file is used by default) | Check `-top and_or` in the Yosys script, or read the module name in `netlist.v` |
| `detailed_route` leaves unrouted nets | Pins were not placed, or the routing layer range is wrong | Confirm `place_pins` succeeded and `-bottom/-top_routing_layer` are legal for the PDK |
| KLayout shows a blank view | Layers not ticked, or an empty GDS | Open the Layers panel and tick met1/met2; confirm `and_or.gds` is not zero bytes |
| CTS (clock tree synthesis) did nothing | No SDC was read, so no clock exists | `read_sdc constraints.sdc` before `clock_tree_synthesis` |

!!! tip "Keep every intermediate artifact"
    The real value of this lab is not the final GDS but the files along the way: `netlist.v` is the synthesis result, `and_or.def` is the placement and routing record, `drc.rpt` is the wiring health check. Lab 2 reads `netlist.v` directly for timing analysis — delete it now and you re-run everything. It also pays to drop a short `README` in each lab directory with tool versions (`yosys -V`, `openroad -version`); six months from now you will be glad you did.

## Next

The netlist and layout exist, but are they correct? Go to [5.3 Lab 2: read timing, fix violations](17-lab-sta.md), read the same netlist with OpenSTA, compute slack, then deliberately break the timing and fix it.

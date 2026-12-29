---
title: A Full Pass with nextpnr
description: From a Yosys JSON netlist and a PCF, run nextpnr-ice40 through packing, placement, and routing, read its timing report, and pack a bitstream for the board.
---

# A Full Pass with nextpnr

The previous chapter described the LUTs and interconnect inside an FPGA; this one makes them run. The tool is nextpnr: it takes a JSON netlist written by Yosys and produces an `.asc` file describing configuration bits. Its three internal stages are exactly the structures from the last chapter, seen through a real tool's log.

## 1. Where nextpnr fits

nextpnr is the general-purpose FPGA place-and-route tool maintained by YosysHQ. "General" refers to its architecture (arch) plugin design: one core, many plugins, one per vendor family. It replaced the earlier arachne-pnr and is still under active development.

| Arch plugin | Command | Device family | Constraint format |
| --- | --- | --- | --- |
| iCE40 | `nextpnr-ice40` | Lattice iCE40 (LP/HX/UP) | `.pcf` (physical constraints file) |
| ECP5 | `nextpnr-ecp5` | Lattice ECP5 | `.lpf` (Lattice preference file) |
| Nexus | `nextpnr-nexus` | Lattice Nexus (Certus-Nexus) | `.pdc` |
| Gowin | `nextpnr-himbaechel` | Gowin GW1N / GW2A and similar | `.cst`, passed as `--vopt cst=<file>` |
| Generic | `nextpnr-generic` | Custom or teaching architectures | Defined by the arch plugin |

!!! note "The input is only two things"
    A JSON netlist from Yosys `write_json` (which cells exist, what connects to what) and a constraint file (which port sits on which physical pin, and the clock frequency). No layout, no LEF, no Liberty — FPGA resources are fixed, so there are no cells to choose.

## 2. Constraints: a PCF for iCE40

A PCF (physical constraints file) holds one constraint per line, simple enough to write by hand. Here is the constraint for this handbook's `and_or`:

```text
# and_or.pcf -- port to physical pin mapping
set_io clk 35
set_io a   36
set_io b   37
set_io c   38
set_io d   39
set_io q   40
```

The pin numbers **must come from your board's schematic**. The numbers above are the values for this handbook's example board; any other board will almost certainly differ, and the classic symptom of a wrong pin is "the bitstream loads fine and nothing happens". The frequency constraint is not in the PCF: it is passed with nextpnr's `--freq` option. That is one difference from ASIC work — an ASIC expresses clocks in SDC, while each FPGA vendor has its own constraint language.

## 3. Four commands

Prepare two source files: `and_or.v` (the four lines of RTL used throughout this handbook) and the `and_or.pcf` above. Then run the following in the same directory:

```bash
# 1) Synthesis: RTL -> gate-level netlist, written as JSON for nextpnr
yosys -p "synth_ice40 -top and_or -json and_or.json" and_or.v
# expect: a "Number of cells" line plus a few SB_LUT4 / SB_DFF entries;
#         and_or.json appears in the directory (tens of KB of text you can open in an editor)

# 2) Place and route: JSON + PCF -> ASC (text form of the configuration bits)
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25
# expect: Device utilisation, then Placing ... cells, then Routing ...,
#         and finally "Max frequency for clock 'clk': ... MHz (PASS at 25.00 MHz)"

# 3) Pack: ASC -> binary bitstream
icepack and_or.asc and_or.bin
# expect: no output on success; and_or.bin is the configuration bitstream

# 4) Load: write the bitstream into the board's configuration flash (board required)
openFPGALoader -b ice40_generic and_or.bin
# expect: the detected cable, IDCODE, and write progress;
#         -b names the board type, and openFPGALoader --detect shows what is connected
```

Three of those options deserve their own explanation:

- `--hx8k` picks the target device. nextpnr must know the exact part because LUT count, BRAM count, and clock networks differ between parts; the spelling is the family name in lower case, e.g. `--up5k`, `--lp8k`.
- `--package ct256` picks the package. The package defines the legal range of pin numbers, so the pins in your PCF must match it. If you are unsure you can omit it and let the tool assign ports freely — in that case the PCF must not contain `set_io`.
- `--freq 25` is a **target frequency constraint** in MHz, used to score timing-driven placement and routing. It does not "set the chip to 25 MHz"; it says "optimize toward 25 MHz and tell me at the end whether you got there".

**You can complete the first three steps without a board.** The flow ends after `icepack`; both `.asc` and `.bin` are artifacts worth keeping, and only step 4 needs hardware. If you cannot even run nextpnr — the machine does not have it, or you only care about synthesis — stopping after step 1 is perfectly reasonable.

## 4. The three internal stages: pack, place, route

The nextpnr log is staged, and each stage corresponds to a concept from the previous chapter:

| Stage | What it does | What the log shows |
| --- | --- | --- |
| pack | Merges LUTs, FFs, and carry chains into device primitives (logic cells, IO cells, BRAM) | `Packing ...` lines, ending with a `Packed logic cells` style count |
| place | Decides which array site each cell occupies; simulated annealing plus timing drive | `Placing N cells`, then annealing progress and a legality check |
| route | Finds a path through the programmable interconnect for every net | `Routing ... arcs`, `Routing complete`, or an unrouted-net count on failure |

Placement is a global optimization problem: shorter connections between cells mean less interconnect delay. nextpnr uses simulated annealing by default, perturbing the placement, evaluating the cost — wirelength and timing together — and accepting or rejecting, until the cost stops improving. `--placer` selects another algorithm, but the legal values differ per arch plugin, so check `nextpnr-ice40 --help`.

Routing is closer to graph search: build a capacity-annotated graph of interconnect resources and search a path for each net. iCE40 ships two routers; `--router router2` is a different algorithm that sometimes does better on congested designs, at the cost of runtime.

<figure markdown>
  ![The FPGA flow](../assets/figures/fig-flow-fpga.svg)
  <figcaption>After one run you can map the log back onto this figure: every Info section you saw is one box.</figcaption>
</figure>

## 5. Reading the timing report

Once routing finishes, nextpnr reports the worst achievable frequency per clock domain. The shape of the output is roughly this (numbers are illustrative and change with device, version, and random seed):

```text
Info: Critical path report for clock 'clk' (posedge -> posedge):
Info: curr total
Info: 2.10  2.10  Source clk
Info: 0.35  2.45    Net clk_global (0,0) -> (5,3)
Info: 0.90  3.35    Net $nextpnr_nand2_... (3,4) -> (5,3)
Info: 0.80  4.15    Net $nextpnr_... (7,1) -> (5,3)
Info: 0.60  4.75  Setup and_or.q
Info: Max frequency for clock 'clk': 210.53 MHz (PASS at 25.00 MHz)
```

Read it as two columns: `curr` is the incremental delay of that row, `total` is the accumulated arrival time. `Net` rows are programmable interconnect delay, the `Setup` row is the flip-flop setup time, and the last line converts total delay into a frequency.

- `PASS at 25.00 MHz` in the last line means the `--freq` target was met; `FAIL at ...` means it was not.
- By default a timing failure makes nextpnr exit non-zero without writing a bitstream. Add `--timing-allow-fail` if you want the bitstream first and optimization later.
- For a machine-readable version, pass `--report report.json` (JSON with per-clock $f_{\max}$ and critical paths) and post-process it in a script.

## 6. Looking at the placement

nextpnr can open a GUI (an X server is required; under WSL2 this means WSLg):

```bash
# Re-run with the GUI: inspect cell placement, congestion heat, and the critical path
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --gui

# No window: export SVG instead, handy for documentation or version control
nextpnr-ice40 --hx8k --package ct256 --json and_or.json --pcf and_or.pcf \
              --asc and_or.asc --freq 25 --placed-svg placed.svg --routed-svg routed.svg
```

`--placed-svg` draws placement only; `--routed-svg` adds the routing. The way to read them: first check whether cells cluster in a few rows (clustering means tightly coupled logic with short wires), then look for dark congestion blocks (dark means that region's interconnect is nearly full, so the router detours or fails outright).

## 7. Side by side with OpenROAD

The same four stages, two completely different sets of algorithms and file formats:

| Stage | nextpnr (FPGA) | OpenROAD (ASIC) | Constraint language |
| --- | --- | --- | --- |
| Input | Yosys JSON netlist | LEF + Liberty + gate-level Verilog netlist | PCF / LPF / CST versus SDC |
| Placement | Simulated annealing with a timing-driven cost | Analytical global placement plus legalization | — |
| Clock | Dedicated global clock network, assigned by the tool | Explicit clock tree synthesis (CTS) required | — |
| Routing | Graph search over interconnect; wire resources are discrete and fixed | Global routing plus detailed routing | — |
| Output | `.asc` → `.bin` configuration bitstream | DEF + GDSII layout | — |

The difference worth remembering is **the clock**: an ASIC clock tree is designed, an FPGA clock network is manufactured in advance. That is why nextpnr has no CTS stage and no `set_clock_uncertainty`.

## 8. How much of the device does this use

An iCE40 HX8K has 7680 logic cells, 32 blocks of 4 kbit BRAM, and a few PLLs. This handbook's `and_or` synthesizes to two or three LUT4s plus one flip-flop, against a denominator of 7680, so the log will show utilization close to 0%.

!!! tip "Why it barely uses any resources"
    Four lines of RTL describe one 5-input combinational function plus a flip-flop. Five inputs do not fit in one LUT4, so it needs at least two LUT levels — and that is the end of it. With 7680 logic cells the device could hold thousands of such modules. To see what "actually full" looks like, read the utilization and timing reports for a RISC-V soft core such as picorv32.

## Next

The flow works, but your machine may not have all the tools yet. [5.1 Setting up the environment](../labs/15-setup.md) installs Yosys, nextpnr, OpenROAD, and KLayout in one pass and gives you a self-check script so you can confirm your versions match this handbook's.

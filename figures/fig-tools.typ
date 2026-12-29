#import "style.typ": *

// 坐标已翻转为 y 向上（520 - y）
#fig(860, 520, {
  panel(30, 346, 800, 150, "front end — verification and synthesis")
  for (i, t) in (
    ("Icarus Verilog", "event simulation"),
    ("Verilator", "compiled sim · lint"),
    ("GTKWave", "waveforms"),
  ).enumerate() {
    card(50 + i * 258, 416, 242, 52, t.at(0), sub: t.at(1), size: 9.5)
  }
  for (i, t) in (
    ("Yosys", "synthesis · techmap"),
    ("SymbiYosys", "formal (SMT)"),
    ("eqy", "logic equivalence"),
  ).enumerate() {
    card(50 + i * 258, 358, 242, 46, t.at(0), sub: t.at(1), size: 9.5)
  }

  arrow((430, 346), (430, 320))
  tag(438, 332, "gate-level netlist", muted, 7.5)

  panel(30, 170, 800, 150, "back end — physical design")
  for (i, t) in (
    ("OpenROAD", "floorplan → route"),
    ("OpenSTA", "static timing"),
    ("KLayout", "DRC · LVS · GDS"),
  ).enumerate() {
    card(50 + i * 258, 242, 242, 50, t.at(0), sub: t.at(1), size: 9.5)
  }
  for (i, t) in (
    ("Magic + Netgen", "layout · LVS"),
    ("ngspice", "SPICE simulation"),
    ("sky130 / gf180", "open PDKs"),
  ).enumerate() {
    card(50 + i * 258, 186, 242, 46, t.at(0), sub: t.at(1), size: 9.5)
  }

  arrow((430, 170), (430, 144))
  tag(438, 156, "same front end, different back end", muted, 7.5)

  panel(30, 26, 800, 118, "FPGA path")
  for (i, t) in (
    ("Yosys synth_ice40", "LUT mapping"),
    ("nextpnr", "place and route"),
    ("IceStorm / Trellis", "bitstream"),
  ).enumerate() {
    card(50 + i * 258, 64, 242, 50, t.at(0), sub: t.at(1), size: 9.5)
  }
  note(30, 10, "iCE40 and ECP5 are documented down to the bitstream; larger devices still need vendor place-and-route.", 7.5)
})

#import "style.typ": *

#set page(width: 660pt, height: auto, margin: 14pt, fill: white)

#diagram(
  ..fstyle,
  node((0, 0), fcard("RTL", sub: "Verilog / SystemVerilog", badge: "01"), name: <f1>),
  node((1, 0), fcard("Synthesis", sub: "Yosys synth_ice40", badge: "02"), name: <f2>),
  node((2, 0), fcard("Tech mapping", sub: "LUT4 + FF + BRAM + DSP", badge: "03"), name: <f3>),
  node((2, 1), fcard("Packing", sub: "LUT + FF → logic cell", badge: "04"), name: <f4>),
  node((1, 1), fcard("Placement", sub: "nextpnr", badge: "05"), name: <f5>),
  node((0, 1), fcard("Routing", sub: "nextpnr · router2", badge: "06"), name: <f6>),
  node((0, 2), fcard("Bitstream", sub: ".asc / .bit", badge: "07"), name: <f7>),
  node((1, 2), fcard("Configure", sub: "openFPGALoader", badge: "08"), name: <f8>),

  edge(<f1>, <f2>, "->"),
  edge(<f2>, <f3>, "->"),
  edge(<f3>, <f4>, "->"),
  edge(<f4>, <f5>, "->"),
  edge(<f5>, <f6>, "->"),
  edge(<f6>, <f7>, "->"),
  edge(<f7>, <f8>, "->"),

  edge(<f6>, <f5>, "->",
    stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
    label: text(size: 7pt, fill: danger)[retry]),
)

#import "style.typ": fstyle, fcard, diagram, node, edge
#import "schematic.typ": card, teal, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "05",
  title: "FPGA 全流程",
  sub: "FPGA flow",
  foot: [技术映射后 LUT 与 FF 打包成逻辑单元；布线失败会退回布局重试（红色虚线 retry）],
)[
  #scale(87%, reflow: true)[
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
  ]
]

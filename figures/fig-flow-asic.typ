#import "style.typ": fstyle, fcard, diagram, node, edge
#import "schematic.typ": card, teal, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "04",
  title: "ASIC 全流程",
  sub: "ASIC flow",
  foot: [RTL 到 GDSII 共九步；signoff 查出问题会打回布局重做（红色虚线 rework）],
)[
  #scale(87%, reflow: true)[
    // fletcher 的 y 轴向下，第一行在最上
    #diagram(
      ..fstyle,
      node((0, 0), fcard("RTL", sub: "Verilog · VHDL", badge: "01"), name: <s1>),
      node((1, 0), fcard("Simulation", sub: "iverilog · Verilator", badge: "02"), name: <s2>),
      node((2, 0), fcard("Synthesis", sub: "Yosys · techmap · abc", badge: "03"), name: <s3>),
      node((2, 1), fcard("Floorplan", sub: "+ power grid", badge: "04"), name: <s4>),
      node((1, 1), fcard("Placement", sub: "OpenROAD", badge: "05"), name: <s5>),
      node((0, 1), fcard("CTS + STA", sub: "clock tree · timing", badge: "06"), name: <s6>),
      node((0, 2), fcard("Routing", sub: "global → detailed", badge: "07"), name: <s7>),
      node((1, 2), fcard("Signoff", sub: "DRC · LVS · STA", badge: "08"), name: <s8>),
      node((2, 2), fcard("GDSII", sub: "tapeout", badge: "09"), name: <s9>),

      edge(<s1>, <s2>, "->"),
      edge(<s2>, <s3>, "->"),
      edge(<s3>, <s4>, "->"),
      edge(<s4>, <s5>, "->"),
      edge(<s5>, <s6>, "->"),
      edge(<s6>, <s7>, "->"),
      edge(<s7>, <s8>, "->"),
      edge(<s8>, <s9>, "->"),

      edge(<s8>, <s5>, "->",
        stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
        label: text(size: 7pt, fill: danger)[rework]),
    )
  ]
]

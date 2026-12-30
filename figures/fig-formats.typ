#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "06",
  title: "三类设计数据",
  sub: "file formats",
  foot: [设计数据、库与 PDK、物理与寄生三组；每一级都靠文件格式交接，这才让工具可以互换],
)[
  #scale(63%, reflow: true)[
    // CeTZ 的 y 轴向上，下面所有坐标已按 548 - y 翻转
    #canvas(length: 1pt, {
      panel(30, 382, 720, 140, "design data")
      ncard(50, 402, 220, 84, "RTL", sub: ".v / .sv")
      ncard(280, 402, 220, 84, "Constraints", sub: ".sdc / .xdc")
      ncard(510, 402, 220, 84, "Netlist", sub: ".v / .blif / .json")

      panel(30, 234, 720, 118, "libraries and PDK")
      ncard(50, 250, 335, 66, "Timing and power", sub: ".lib (Liberty)")
      ncard(405, 250, 325, 66, "Physical abstract", sub: ".lef (tech + cells)")

      panel(30, 32, 720, 172, "physical and parasitics")
      ncard(50, 52, 220, 116, "Placed and routed", sub: ".def")
      ncard(280, 52, 220, 116, "Parasitics", sub: ".spef")
      ncard(510, 52, 220, 116, "Layout", sub: ".gds / .oas", tone: "accent")

      arrow((390, 382), (390, 352))
      tag(470, 364, "synthesis reads all three", muted, 7.5)
      arrow((390, 234), (390, 204))
      tag(470, 216, "place and route needs .lef + netlist", muted, 7.5)
    })
  ]
]

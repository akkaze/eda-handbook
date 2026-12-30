#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "08",
  title: "RTL 到网表",
  sub: "RTL → netlist",
  foot: [5 个单元、1 个时钟、1 个寄存器——这就是一路活到流片的网表],
)[
  #scale(55%, reflow: true)[
    // 坐标已翻转为 y 向上（330 - y）
    #canvas(length: 1pt, {
      codecard(30, 110, 320, 176, (
        "module and_or (",
        "  input  a, b, c, d, clk,",
        "  output reg q",
        ");",
        "  wire y = (a & b) | (~c & d);",
        "  always @(posedge clk)",
        "    q <= y;",
        "endmodule",
      ), size: 7.5)

      arrow((350, 198), (400, 198))
      ncard(400, 172, 110, 52, "Synthesis", sub: "Yosys", size: 9.5)

      panel(534, 96, 330, 208, "netlist — gate level")
      ncard(552, 222, 90, 42, "nand2_1", size: 8.5)
      ncard(662, 222, 90, 42, "nand2_1", size: 8.5)
      ncard(772, 222, 74, 42, "nand2_1", size: 8)
      ncard(552, 156, 90, 42, "inv_1", size: 8.5)
      ncard(662, 156, 90, 42, "dfxtp_1", size: 8.5)
      arrow((510, 198), (534, 198))

      arrow((700, 96), (700, 62))
      ncard(610, 16, 180, 46, "GDSII", sub: "after place and route", tone: "accent", size: 9.5)
    })
  ]
]

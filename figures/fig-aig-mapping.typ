#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "09",
  title: "OR 变成 NAND",
  sub: "AIG mapping",
  foot: [库里可能没有 OR 单元，但 OR 就是两个反相输入的 NAND；反相会并进前级门，只多一级、不多两个门],
)[
  #scale(59%, reflow: true)[
    #canvas(length: 1pt, {
      ncard(30, 84, 170, 74, "OR(x, y)", sub: "¬(¬x · ¬y)", size: 11)
      arrow((200, 121), (262, 121))
      tag(231, 108, "AIG", muted, 7.5)

      ncard(262, 84, 176, 74, "AND node", sub: "two inverted edges", size: 10.5)
      arrow((438, 121), (500, 121))
      tag(469, 108, "techmap", muted, 7.5)

      ncard(500, 84, 150, 74, "nand2_1", sub: "one library cell", size: 10.5)
      arrow((650, 121), (706, 121))

      ncard(706, 84, 100, 74, "y", tone: "accent", size: 11)
    })
  ]
]

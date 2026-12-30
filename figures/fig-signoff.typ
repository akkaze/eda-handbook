#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "14",
  title: "签核六项检查",
  sub: "signoff checks",
  foot: [签核用签核级模型把成品版图再查一遍；流程里的估算不能替代它，查出问题就 ECO 回去改],
)[
  #scale(56%, reflow: true)[
    // 坐标已翻转为 y 向上（400 - y）
    #canvas(length: 1pt, {
      ncard(30, 310, 180, 56, "Routed layout", sub: ".def / .gds", size: 9.5)
      arrow((210, 338), (252, 338))

      panel(252, 150, 440, 228, "six independent checks")
      let checks = (("DRC", "geometry"), ("LVS", "connectivity"), ("STA", "timing"),
        ("RCX", "parasitics"), ("IR drop", "power"), ("Antenna", "charge"))
      for (i, c) in checks.enumerate() {
        let col = calc.rem(i, 3)
        let row = calc.floor(i / 3)
        ncard(272 + col * 138, 270 - row * 96, 124, 78, c.at(0), sub: c.at(1), size: 9.5)
      }

      arrow((692, 338), (734, 338))
      ncard(734, 310, 112, 56, "Tapeout", sub: "GDSII + reports", tone: "accent", size: 9)

      elbow(((560, 150), (560, 100), (120, 100), (120, 310)), color: danger, dashed: true)
      tag(330, 86, "ECO · resize · reroute", danger, 7.5)
    })
  ]
]

#import "style.typ": *

// 坐标已翻转为 y 向上（400 - y）
#fig(880, 400, {
  card(30, 310, 180, 56, "Routed layout", sub: ".def / .gds", size: 9.5)
  arrow((210, 338), (252, 338))

  panel(252, 150, 440, 228, "six independent checks")
  let checks = (("DRC", "geometry"), ("LVS", "connectivity"), ("STA", "timing"),
    ("RCX", "parasitics"), ("IR drop", "power"), ("Antenna", "charge"))
  for (i, c) in checks.enumerate() {
    let col = calc.rem(i, 3)
    let row = calc.floor(i / 3)
    card(272 + col * 138, 270 - row * 96, 124, 78, c.at(0), sub: c.at(1), size: 9.5)
  }

  arrow((692, 338), (734, 338))
  card(734, 310, 112, 56, "Tapeout", sub: "GDSII + reports", tone: "accent", size: 9)

  elbow(((560, 150), (560, 100), (120, 100), (120, 310)), color: danger, dashed: true)
  tag(330, 86, "ECO · resize · reroute", danger, 7.5)

  note(30, 50, "Signoff re-checks the finished layout with signoff-grade models;", 8.3)
  note(30, 32, "in-flow estimates are not a substitute.", 8.3)
})

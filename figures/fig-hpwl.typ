#import "style.typ": *

// 坐标已翻转为 y 向上（330 - y）
#fig(840, 330, {
  panel(30, 40, 420, 268, "one net, five pins")

  draw.rect((82, 68), (362, 240), radius: 2, fill: rgb("#eaf2f4"),
    stroke: (paint: teal, thickness: 1pt, dash: "dashed"))

  let pins = ((104, 184), (250, 204), (338, 140), (146, 64), (304, 56))
  for (i, p) in pins.enumerate() {
    card(p.at(0), p.at(1), 44, 26, "c" + str(i + 1), size: 8)
  }

  meas((82, 54), (362, 54))
  tag(222, 40, "max x − min x", danger, 7)
  meas((66, 68), (66, 240))
  draw.content((50, 154), anchor: "mid", angle: -90deg,
    text(font: mono, size: 7.5pt, fill: danger)[max y − min y])

  draw.content((480, 254), anchor: "west", text(font: sans, size: 12pt, weight: "bold", fill: ink)[HPWL(net)])
  draw.content((480, 224), anchor: "west", text(font: mono, size: 8.5pt, fill: teal)[= (max x − min x)])
  draw.content((480, 206), anchor: "west", text(font: mono, size: 8.5pt, fill: teal)[  + (max y − min y)])
  draw.content((480, 170), anchor: "west", text(font: mono, size: 8.5pt, fill: ink)[Total wirelength = Σ HPWL])
  note(480, 130, "No routing needed, so placement can score", 8.3)
  note(480, 112, "millions of moves per second.", 8.3)
  note(480, 82, "It is blind to congestion — which is why", 8.3)
  note(480, 64, "placement also penalizes density.", 8.3)
})

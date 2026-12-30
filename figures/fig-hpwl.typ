#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "10",
  title: "半周长线长估算",
  sub: "HPWL",
  foot: [HPWL 只量外框、不用真布线，布局每秒能估几百万次；代价是看不见拥塞，密度得另算],
)[
  #scale(68%, reflow: true)[
    // 坐标已翻转为 y 向上（330 - y）
    #canvas(length: 1pt, {
      panel(30, 40, 420, 268, "one net, five pins")

      draw.rect((82, 68), (362, 240), radius: 2, fill: soft,
        stroke: (paint: teal, thickness: 1pt, dash: "dashed"))

      let pins = ((104, 184), (250, 204), (338, 140), (146, 64), (304, 56))
      for (i, p) in pins.enumerate() {
        ncard(p.at(0), p.at(1), 44, 26, "c" + str(i + 1), size: 8)
      }

      meas((82, 54), (362, 54))
      tag(222, 40, "max x − min x", danger, 7)
      meas((66, 68), (66, 240))
      draw.content((50, 154), anchor: "mid", angle: -90deg,
        text(font: mono-font, size: 7.5pt, fill: danger)[max y − min y])

      draw.content((480, 254), anchor: "west", text(font: body-font, size: 12pt, weight: "bold", fill: ink)[HPWL(net)])
      draw.content((480, 224), anchor: "west", text(font: mono-font, size: 8.5pt, fill: teal)[= (max x − min x)])
      draw.content((480, 206), anchor: "west", text(font: mono-font, size: 8.5pt, fill: teal)[  + (max y − min y)])
      draw.content((480, 170), anchor: "west", text(font: mono-font, size: 8.5pt, fill: ink)[Total wirelength = Σ HPWL])
      note(480, 130, "No routing needed, so placement can score", 8.3)
      note(480, 112, "millions of moves per second.", 8.3)
      note(480, 82, "It is blind to congestion — which is why", 8.3)
      note(480, 64, "placement also penalizes density.", 8.3)
    })
  ]
]

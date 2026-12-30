#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "12",
  title: "时钟树与 skew",
  sub: "clock tree",
  foot: [skew = 最大叶延迟 − 最小叶延迟，latency 是源到叶的延迟；目标是 skew 小、latency 有界],
)[
  #scale(68%, reflow: true)[
    // 坐标已翻转为 y 向上（300 - y）
    #canvas(length: 1pt, {
      ncard(30, 128, 128, 56, "Clock source", sub: "PLL / pad", size: 9.5)
      ncard(212, 138, 76, 44, "buf", size: 9.5)
      ncard(360, 216, 76, 44, "buf", size: 9.5)
      ncard(360, 60, 76, 44, "buf", size: 9.5)

      let leaves = ((520, 240), (520, 138), (520, 36))
      for (i, p) in leaves.enumerate() {
        ncard(p.at(0), p.at(1), 118, 44, "FF leaf " + str(i + 1), size: 9)
      }

      draw.line((158, 156), (212, 160), stroke: 1.1pt + teal)
      draw.line((288, 160), (360, 238), stroke: 1.1pt + teal)
      draw.line((288, 160), (360, 82), stroke: 1.1pt + teal)
      draw.line((436, 238), (520, 262), stroke: 1.1pt + teal)
      draw.line((436, 238), (520, 160), stroke: 1.1pt + teal)
      draw.line((436, 82), (520, 58), stroke: 1.1pt + teal)
      for p in ((212, 160), (360, 238), (360, 82)) {
        draw.circle(p, radius: 2.6, fill: teal, stroke: none)
      }
    })
  ]
]

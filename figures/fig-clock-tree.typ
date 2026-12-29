#import "style.typ": *

// 坐标已翻转为 y 向上（300 - y）
#fig(860, 300, {
  card(30, 128, 128, 56, "Clock source", sub: "PLL / pad", size: 9.5)
  card(212, 138, 76, 44, "buf", size: 9.5)
  card(360, 216, 76, 44, "buf", size: 9.5)
  card(360, 60, 76, 44, "buf", size: 9.5)

  let leaves = ((520, 240), (520, 138), (520, 36))
  for (i, p) in leaves.enumerate() {
    card(p.at(0), p.at(1), 118, 44, "FF leaf " + str(i + 1), size: 9)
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

  note(30, 24, "skew = max leaf delay − min leaf delay", 8.5, ink)
  note(330, 24, "latency = source → leaf delay; goal: small skew, bounded latency", 8, muted)
})

#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": card as ncard, arrow, tag, note, panel
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let violet = rgb("#6b4fa0")
#let amber = rgb("#b8791f")

#card(
  num: "29",
  title: "两个时钟模式，两个方向",
  sub: "clock mode × arrival / required",
  foot: [上：时钟延迟算不算。下：两个数字各往哪边走。slack 永远是 required 减去 arrival，两者都相对同一个发射时钟沿],
)[
  #canvas(length: 1pt, {
    // ---------- 上：Ideal 与 Propagated ----------
    // 左栏：Ideal
    draw.content((110, 362), text(size: 7.6pt, weight: "bold", fill: muted)[Ideal · 默认 · 布局布线之前])
    draw.rect((83, 316), (137, 342), radius: 4, fill: soft, stroke: 0.9pt + line-c)
    draw.content((110, 329), text(size: 7pt, weight: "bold", fill: ink)[clk 源])

    draw.rect((24, 208), (80, 246), radius: 4, fill: white, stroke: 0.9pt + line-c)
    draw.content((52, 233), text(size: 7pt, weight: "bold", fill: ink)[FF1])
    draw.content((52, 219), text(size: 6.4pt, fill: muted)[发射])
    draw.rect((140, 208), (196, 246), radius: 4, fill: white, stroke: 0.9pt + line-c)
    draw.content((168, 233), text(size: 7pt, weight: "bold", fill: ink)[FF2])
    draw.content((168, 219), text(size: 6.4pt, fill: muted)[捕获])

    draw.line((110, 316), (52, 250), stroke: (paint: muted, thickness: 1pt, dash: "dashed"),
      mark: (end: "stealth", fill: muted, scale: 0.5))
    draw.line((110, 316), (168, 250), stroke: (paint: muted, thickness: 1pt, dash: "dashed"),
      mark: (end: "stealth", fill: muted, scale: 0.5))
    tag(66, 286, "0", muted, 7)
    tag(152, 286, "0", muted, 7)

    draw.content((110, 190), text(size: 7pt, fill: muted)[延迟丢弃、skew 记 0 → 只做预算])

    // 右栏：Propagated
    draw.content((330, 362), text(size: 7.6pt, weight: "bold", fill: teal)[Propagated · 布局布线之后])
    draw.rect((303, 316), (357, 342), radius: 4, fill: rgb("#e2eff2"), stroke: 0.9pt + teal)
    draw.content((330, 329), text(size: 7pt, weight: "bold", fill: teal)[clk 源])

    draw.rect((244, 208), (300, 246), radius: 4, fill: white, stroke: 0.9pt + line-c)
    draw.content((272, 233), text(size: 7pt, weight: "bold", fill: ink)[FF1])
    draw.content((272, 219), text(size: 6.4pt, fill: muted)[发射])
    draw.rect((360, 208), (416, 246), radius: 4, fill: white, stroke: 0.9pt + line-c)
    draw.content((388, 233), text(size: 7pt, weight: "bold", fill: ink)[FF2])
    draw.content((388, 219), text(size: 6.4pt, fill: muted)[捕获])

    draw.line((330, 316), (272, 250), stroke: 1.1pt + amber,
      mark: (end: "stealth", fill: amber, scale: 0.5))
    draw.line((330, 316), (388, 250), stroke: 1.1pt + blue,
      mark: (end: "stealth", fill: blue, scale: 0.5))
    tag(287, 288, "t_clk1", amber, 7)
    tag(374, 288, "t_clk2", blue, 7)

    draw.content((330, 190), text(size: 7pt, fill: teal)[skew = t_clk2 − t_clk1：变成实测量])

    // 分隔
    draw.line((15, 176), (425, 176), stroke: (paint: line-c, thickness: 0.8pt, dash: "dashed"))

    // ---------- 下：前向 arrival / 后向 required ----------
    draw.rect((18, 100), (86, 150), radius: 4, fill: white, stroke: 0.9pt + line-c)
    draw.content((52, 138), text(size: 7.2pt, weight: "bold", fill: ink)[FF1])
    draw.content((52, 120), text(size: 6.4pt, fill: muted)[t_cq])
    draw.rect((150, 100), (282, 150), radius: 4, fill: soft, stroke: 0.9pt + line-c)
    draw.content((216, 138), text(size: 7.2pt, weight: "bold", fill: ink)[组合逻辑])
    draw.content((216, 120), text(size: 6.4pt, fill: muted)[t_logic])
    draw.rect((344, 100), (412, 150), radius: 4, fill: white, stroke: 0.9pt + line-c)
    draw.content((378, 138), text(size: 7.2pt, weight: "bold", fill: ink)[FF2])
    draw.content((378, 120), text(size: 6.4pt, fill: muted)[t_setup])

    draw.line((86, 128), (150, 128), stroke: 1.1pt + ink,
      mark: (end: "stealth", fill: ink, scale: 0.5))
    draw.line((282, 128), (344, 128), stroke: 1.1pt + ink,
      mark: (end: "stealth", fill: ink, scale: 0.5))

    // 前向：向右
    draw.line((52, 160), (378, 160), stroke: 1.2pt + teal,
      mark: (end: "stealth", fill: teal, scale: 0.55))
    draw.content((216, 168), text(size: 7pt, fill: teal)[arrival：正向逐级累加（transition → 延迟 → 新 transition）])

    // 后向：向左
    draw.line((378, 90), (52, 90), stroke: 1.2pt + blue,
      mark: (end: "stealth", fill: blue, scale: 0.55))
    draw.content((216, 82), text(size: 7pt, fill: blue)[required：从终点往回扣，按 setup / hold 逐段减])

    // ---------- 底：slack ----------
    draw.rect((18, 30), (412, 64), radius: 5, fill: rgb("#eef5f7"), stroke: 0.9pt + teal)
    draw.content((215, 47), text(size: 8pt, fill: ink)[slack = required − arrival，两者都相对同一个发射时钟沿记录])
  })
]

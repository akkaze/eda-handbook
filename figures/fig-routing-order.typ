#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "23",
  title: "顺序决定结果",
  sub: "same nets, two orders",
  foot: [示意：四根线代表上万根线，重点是顺序效应本身，而不是这个例子],
)[
  #scale(63%, reflow: true)[
    // 图 3：顺序依赖——换个顺序，结果天差地别
    #canvas(length: 1pt, {
      // 左：顺序 A
      panel(30, 120, 340, 250, "order A   e1 → e2 → e3 → e4")
      let rowsA = (
        ("e1", "claims the best resource", ink),
        ("e2", "forced to detour", muted),
        ("e3", "detours again", muted),
        ("e4", "takes the longest path", muted),
      )
      for (i, r) in rowsA.enumerate() {
        let y = 300 - i * 42
        ncard(48, y, 46, 30, r.at(0), size: 8.5)
        draw.content((106, y + 15), anchor: "west",
          text(font: body-font, size: 8.5pt, fill: r.at(2))[#r.at(1)])
      }
      draw.content((48, 142), anchor: "west",
        text(font: body-font, size: 8pt, fill: muted)[congestion skewed, often still converges])

      // 右：顺序 B
      panel(410, 120, 340, 250, "order B   e4 → e3 → e2 → e1")
      let rowsB = (
        ("e4", "claims the best resource", ink),
        ("e3", "forced to detour", muted),
        ("e2", "detours elsewhere", muted),
        ("e1", "a different layout entirely", muted),
      )
      for (i, r) in rowsB.enumerate() {
        let y = 300 - i * 42
        ncard(428, y, 46, 30, r.at(0), size: 8.5)
        draw.content((486, y + 15), anchor: "west",
          text(font: body-font, size: 8.5pt, fill: r.at(2))[#r.at(1)])
      }
      draw.content((428, 142), anchor: "west",
        text(font: body-font, size: 8pt, fill: muted)[a completely different distribution])

      // 文献数据
      draw.rect((30, 40), (750, 104), radius: 4, fill: danger.transparentize(88%),
        stroke: (paint: danger, thickness: 0.9))
      draw.content((46, 82), anchor: "west",
        text(font: mono-font, size: 9pt, weight: "bold", fill: danger)[VTR 8: after 200 iterations, cost differences grow to 10²⁰×])
      draw.content((46, 60), anchor: "west",
        text(font: body-font, size: 8pt, fill: danger)[Order changes quality, and can even decide whether the router converges at all.])
    })
  ]
]

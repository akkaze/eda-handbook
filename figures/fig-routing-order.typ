#import "style.typ": *

// 图 3：顺序依赖——换个顺序，结果天差地别
#fig(780, 430, {
  draw.content((40, 388), anchor: "west",
    text(font: sans, size: 9pt, weight: "bold", fill: ink)[same nets, two orders])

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
    card(48, y, 46, 30, r.at(0), size: 8.5)
    draw.content((106, y + 15), anchor: "west",
      text(font: sans, size: 8.5pt, fill: r.at(2))[#r.at(1)])
  }
  draw.content((48, 142), anchor: "west",
    text(font: sans, size: 8pt, fill: muted)[congestion skewed, often still converges])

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
    card(428, y, 46, 30, r.at(0), size: 8.5)
    draw.content((486, y + 15), anchor: "west",
      text(font: sans, size: 8.5pt, fill: r.at(2))[#r.at(1)])
  }
  draw.content((428, 142), anchor: "west",
    text(font: sans, size: 8pt, fill: muted)[a completely different distribution])

  // 文献数据
  draw.rect((30, 40), (750, 104), radius: 4, fill: rgb("#f6e7e4"),
    stroke: (paint: danger, thickness: 0.9))
  draw.content((46, 82), anchor: "west",
    text(font: mono, size: 9pt, weight: "bold", fill: danger)[VTR 8: after 200 iterations, cost differences grow to 10²⁰×])
  draw.content((46, 60), anchor: "west",
    text(font: sans, size: 8pt, fill: danger)[Order changes quality, and can even decide whether the router converges at all.])

  note(30, 16, "Conceptual: the four nets stand for tens of thousands; the point is the ordering effect, not this example.", 7.5)
})

#import "style.typ": *

// 图 7：四个根源如何叠加（自定义卡片排版，避免标题与说明重叠）
#fig(720, 540, {
  let items = (
    ("01", "Combinatorial complexity", "Tens of thousands of nets share one resource graph.", "the problem itself is hard"),
    ("02", "Serial nature + order dependence", "One net at a time; early decisions change later costs.", "hard to parallelise, order-sensitive"),
    ("03", "A* search cost", "Congested regions expand many nodes per net.", "each search is expensive"),
    ("04", "Slow iterative convergence", "Prices rise round by round; rerouting breeds new conflicts.", "many rounds, no monotone gain"),
  )
  for (i, it) in items.enumerate() {
    let y = 436 - i * 100
    draw.rect((40, y), (680, y + 76), radius: 4, fill: soft, stroke: (paint: line-c, thickness: 0.9))
    draw.rect((52, y + 52), (74, y + 68), radius: 6, fill: teal, stroke: none)
    draw.content((63, y + 60), text(font: mono, size: 7pt, fill: white, weight: "bold")[#it.at(0)])
    draw.content((86, y + 60), anchor: "west",
      text(font: sans, size: 10pt, weight: "bold", fill: ink)[#it.at(1)])
    draw.content((86, y + 38), anchor: "west",
      text(font: sans, size: 8.2pt, fill: ink)[#it.at(2)])
    draw.content((86, y + 20), anchor: "west",
      text(font: mono, size: 7.5pt, fill: danger)[→ #it.at(3)])
    if i < 3 {
      arrow((360, y), (360, y - 24))
    }
  }

  draw.rect((40, 20), (680, 96), radius: 5, fill: rgb("#eaf3f5"),
    stroke: (paint: teal, thickness: 0.9))
  draw.content((58, 74), anchor: "west",
    text(font: mono, size: 9pt, weight: "bold", fill: teal)[nets × cost per search × iterations = total time])
  draw.content((58, 46), anchor: "west",
    text(font: sans, size: 8.2pt, fill: ink)[Multiply, not add: each factor is large on its own, and they compound.])
})

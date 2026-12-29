#import "style.typ": *

// 图 1：组合复杂性——一根线要和上万根线抢地盘
#fig(720, 400, {
  // 左侧：边界框套边界框
  draw.rect((40, 70), (380, 330), radius: 6, fill: white,
    stroke: (paint: teal, thickness: 1.2))
  draw.content((54, 314), anchor: "west",
    text(font: sans, size: 8.5pt, fill: teal)[one net's default bounding box])

  draw.rect((66, 104), (354, 296), radius: 4, fill: rgb("#f6e7e4"),
    stroke: (paint: danger, thickness: 1, dash: "dashed"))
  draw.content((210, 200), anchor: "mid",
    text(font: sans, size: 10pt, weight: "bold", fill: danger)[overlapping bounding boxes])
  draw.content((210, 178), anchor: "mid",
    text(font: mono, size: 8.5pt, fill: danger)[> 10,000 other nets])

  // 中间箭头
  arrow((380, 200), (430, 200))

  // 右侧：统计
  draw.content((452, 288), anchor: "west",
    text(font: sans, size: 30pt, weight: "bold", fill: ink)[89.4%])
  draw.content((452, 258), anchor: "west",
    text(font: sans, size: 9.5pt, fill: muted)[of all nets are in this state])
  draw.content((452, 214), anchor: "west",
    text(font: sans, size: 8.5pt, fill: ink)[Routing one net is not an independent])
  draw.content((452, 196), anchor: "west",
    text(font: sans, size: 8.5pt, fill: ink)[search on an empty map.])
  draw.content((452, 164), anchor: "west",
    text(font: sans, size: 8.5pt, fill: muted)[Every choice changes the resources])
  draw.content((452, 146), anchor: "west",
    text(font: sans, size: 8.5pt, fill: muted)[that every other net can see.])
  draw.content((452, 106), anchor: "west",
    text(font: mono, size: 7.5pt, fill: teal)[CoreScore 1700 · conceptual])

  note(40, 32, "The boxes are drawn to scale of the idea, not of the layout: what matters is nesting, not area.", 7.5)
})

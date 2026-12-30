#import "style.typ": *

// 图 B：导线变圆点，开关变箭头
#fig(780, 360, {
  // 左：tile 片段
  draw.rect((26, 60), (270, 320), radius: 6, fill: rgb("#f7fbfc"),
    stroke: (paint: teal, thickness: 1))
  draw.content((40, 304), anchor: "west",
    text(font: mono, size: 7.5pt, fill: teal)[Site X2Y3 / lc0_lut])

  card(44, 240, 96, 40, "lc0_lut", size: 8)
  card(156, 240, 96, 40, "lc0_ff", size: 8)
  draw.line((92, 240), (92, 206), stroke: 1.3pt + rgb("#7fa3ad"))
  draw.line((204, 240), (204, 206), stroke: 1.3pt + rgb("#7fa3ad"))
  draw.content((92, 194), anchor: "mid", text(font: mono, size: 6.5pt, fill: rgb("#5b7c86"))[lut_out])
  draw.content((204, 194), anchor: "mid", text(font: mono, size: 6.5pt, fill: rgb("#5b7c86"))[ff_d])

  // 三条 PIP
  for (i, y) in ((0, 168), (1, 140), (2, 112)) {
    draw.line((60, y), (240, y), stroke: 1.3pt + rgb("#7fa3ad"))
    draw.line((150 + i * 22, y - 6), (176 + i * 22, y + 6), stroke: 1.5pt + teal)
    draw.circle((150 + i * 22, y - 6), radius: 1.8, fill: teal, stroke: none)
  }
  draw.content((60, 86), anchor: "west",
    text(font: sans, size: 7.5pt, fill: muted)[PIP：可编程开关，把两根线接起来])

  // 中间箭头
  arrow((272, 190), (346, 190), thickness: 1.6)
  draw.content((309, 204), anchor: "mid",
    text(font: mono, size: 7.5pt, fill: teal)[build_graph()])

  // 右：资源图（一条链，不交叉）
  let nodes = (
    ("n_lut_out", 390, 286),
    ("n_track_a", 470, 226),
    ("n_track_b", 550, 286),
    ("n_lut_in", 630, 226),
    ("n_ff_q", 710, 166),
  )
  for n in nodes {
    draw.circle((n.at(1), n.at(2)), radius: 5.5, fill: teal, stroke: white)
    draw.content((n.at(1), n.at(2) + 17), anchor: "mid",
      text(font: mono, size: 6.8pt, fill: ink)[#n.at(0)])
  }
  for i in range(4) {
    let p = nodes.at(i)
    let q = nodes.at(i + 1)
    draw.line((p.at(1), p.at(2)), (q.at(1), q.at(2)), stroke: 1.2pt + rgb("#7fa3ad"),
      mark: (end: "stealth", fill: rgb("#7fa3ad"), scale: 0.45, width: 0.7pt))
  }
  draw.content((390, 76), anchor: "west",
    text(font: sans, size: 8pt, fill: muted)[WIRE → 节点　PIP → 有向边])

  note(26, 26, "布线器不认识 tile、BEL 和开关：它只看到一张有向图，每条边走一次就占一份容量。", 8)
})

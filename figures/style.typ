// 全站插图共用样式。规则：插图优先用 Typst（节点图用 fletcher，自由几何用 cetz），
// 其次 D2，最后 drawsvg。坐标以 pt 为单位。

#import "@preview/fletcher:0.6.0" as f: diagram, node, edge
#import "@preview/cetz:0.3.4": canvas, draw

#let ink = rgb("#1b2a30")
#let teal = rgb("#0f5b6b")
#let teal-2 = rgb("#2f7f8f")
#let soft = rgb("#eef5f7")
#let softer = rgb("#f7fbfc")
#let line-c = rgb("#cddadf")
#let muted = rgb("#6a737d")
#let danger = rgb("#c0392b")
#let blue = rgb("#2f6fd0")
#let white = rgb("#ffffff")

// 字体：拉丁字形用 DejaVu，中文回退到 Noto Sans CJK SC（与站点正文一致）
#let sans = ("DejaVu Sans", "Noto Sans CJK SC")
#let mono = ("DejaVu Sans Mono", "Noto Sans Mono CJK SC")

// ---------------- fletcher：节点卡片 ----------------

// 节点内容：编号胶囊 + 标题 + 副标题
#let fcard(title, sub: none, badge: none, width: 150pt) = block(
  width: width, inset: (x: 9pt, y: 8pt),
  {
    set text(font: sans, size: 10pt, fill: ink)
    set par(leading: 0.55em)
    if badge != none {
      grid(columns: (auto, 1fr), column-gutter: 6pt, align: (left + horizon, left + horizon),
        box(fill: teal, inset: (x: 4pt, y: 1.5pt), radius: 5pt,
          text(font: mono, size: 6.5pt, fill: white, weight: "bold")[#badge]),
        text(weight: "bold")[#title])
      if sub != none { text(size: 8pt, fill: muted)[#sub] }
    } else {
      text(weight: "bold")[#title]
      if sub != none { text(size: 8pt, fill: muted)[#sub] }
    }
  },
)

// 一张 fletcher 图：统一节点样式。用法：#diagram(..fstyle, node(...), edge(...))
#let fstyle = (
  spacing: 26pt,
  node-stroke: 0.9pt + line-c,
  node-fill: soft,
  node-corner-radius: 4pt,
  edge-stroke: 1.1pt + teal,
  mark-scale: 55%,
)

// 小标签节点（无边框）
#let flabel(body, size: 8pt) = node(
  stroke: none, fill: none,
  text(font: sans, size: size, fill: muted)[#body],
)

// ---------------- cetz：自由几何 ----------------

#let fig(width, height, body) = {
  set page(width: width * 1pt, height: height * 1pt, margin: 0pt, fill: white)
  canvas(length: 1pt, body)
}

#let card(x, y, w, h, title, sub: none, badge: none, tone: "card", size: 10.5) = {
  let fill = if tone == "accent" { rgb("#dcebee") } else { soft }
  draw.rect((x, y), (x + w, y + h), radius: 4, fill: fill, stroke: (paint: line-c, thickness: 0.9))
  if badge != none {
    // y 轴向上：胶囊贴卡片左上角
    draw.rect((x + 8, y + h - 21), (x + 26, y + h - 8), radius: 6, fill: teal, stroke: none)
    draw.content((x + 17, y + h - 14.6), text(font: mono, size: 7 * 1pt, fill: white, weight: "bold")[#badge])
    draw.content((x + w / 2, y + h / 2 - 4), anchor: "mid",
      text(font: sans, size: size * 1pt, weight: "bold", fill: ink)[#title])
  } else {
    draw.content((x + w / 2, y + h / 2 + if sub != none { 4 } else { -3 }), anchor: "mid",
      text(font: sans, size: size * 1pt, weight: "bold", fill: ink)[#title])
  }
  if sub != none {
    draw.content((x + w / 2, y + h / 2 - 12), anchor: "mid",
      text(font: sans, size: 8 * 1pt, fill: muted)[#sub])
  }
}

#let panel(x, y, w, h, title, fill: softer) = {
  draw.rect((x, y), (x + w, y + h), radius: 6, fill: fill,
    stroke: (paint: line-c, thickness: 0.8, dash: "dashed"))
  draw.content((x + 12, y + h - 14), anchor: "west",
    text(font: sans, size: 8.5 * 1pt, weight: "bold", fill: teal-2, tracking: 0.6pt)[#upper(title)])
}

#let arrow(a, b, color: teal, dashed: false, thickness: 1.1) = {
  draw.line(a, b, stroke: (paint: color, thickness: thickness * 1pt, dash: if dashed { "dashed" } else { none }),
    mark: (end: "stealth", fill: color, scale: 0.55, width: 0.8pt))
}

#let elbow(points, color: teal, dashed: false, thickness: 1.1) = {
  draw.line(..points, stroke: (paint: color, thickness: thickness * 1pt, dash: if dashed { "dashed" } else { none }),
    mark: (end: "stealth", fill: color, scale: 0.55, width: 0.8pt))
}

#let tag(x, y, body, ..rest) = {
  let color = rest.pos().at(0, default: muted)
  let size = rest.pos().at(1, default: 8)
  draw.content((x, y), anchor: "mid", text(font: sans, size: size * 1pt, fill: color)[#body])
}

#let codecard(x, y, w, h, lines, size: 8) = {
  draw.rect((x, y), (x + w, y + h), radius: 5, fill: ink, stroke: none)
  for (i, c) in ("#e06c60", "#e6b34a", "#7fb069").enumerate() {
    draw.circle((x + 12 + i * 10, y + h - 12), radius: 2.6, fill: rgb(c), stroke: none)
  }
  for (i, l) in lines.enumerate() {
    draw.content((x + 12, y + h - 30 - i * 14), anchor: "west",
      text(font: mono, size: size * 1pt, fill: rgb("#e6eef0"))[#raw(l)])
  }
}

#let meas(a, b, color: danger, label: none, rotate: 0) = {
  draw.line(a, b, stroke: (paint: color, thickness: 0.9pt),
    mark: (start: "stealth", end: "stealth", fill: color, scale: 0.45, width: 0.7pt))
  if label != none {
    let mid = ((a.at(0) + b.at(0)) / 2, (a.at(1) + b.at(1)) / 2)
    draw.content(mid, anchor: "mid", angle: rotate,
      text(font: mono, size: 7.5pt, fill: color)[#label])
  }
}

#let note(x, y, body, ..rest) = {
  let size = rest.pos().at(0, default: 8)
  let fill = rest.pos().at(1, default: muted)
  draw.content((x, y), anchor: "west", text(font: sans, size: size * 1pt, fill: fill)[#body])
}

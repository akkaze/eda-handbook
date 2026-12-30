#import "@preview/fletcher:0.6.0" as f: diagram, node, edge
#import "style.typ": fstyle
#import "schematic.typ": card, teal, ink, soft, line-c, muted, danger, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let w = 72pt

// 一件事一种颜色：形状 = 琥珀，连接 = 蓝，电学 = 青，签核 = 紫
#let hues = (
  ink: (fg: rgb("#10333d"), bg: rgb("#e8eef0"), line: rgb("#4a5b63")),
  amber: (fg: rgb("#8a5a12"), bg: rgb("#fdf2de"), line: rgb("#c8891c")),
  blue: (fg: rgb("#1e4fa0"), bg: rgb("#e9f0fb"), line: rgb("#2f6fd0")),
  teal: (fg: rgb("#0b4d5b"), bg: rgb("#e2eff2"), line: rgb("#0f5b6b")),
  violet: (fg: rgb("#553a91"), bg: rgb("#f1edfa"), line: rgb("#6b4fa0")),
)

#let n(title, badge, sub: none, hue: hues.ink) = block(
  width: w, inset: (x: 5pt, y: 5.5pt), radius: 4pt,
  fill: hue.bg, stroke: 1.1pt + hue.line,
)[
  #set text(size: 7.6pt)
  #set par(leading: 0.5em)
  #box(fill: hue.line, inset: (x: 3pt, y: 1pt), radius: 5pt,
    text(size: 5.6pt, fill: white, weight: "bold")[#badge])
  #linebreak()
  #text(weight: "bold", fill: hue.fg)[#title]
  #if sub != none { linebreak(); text(size: 6.2pt, fill: rgb("#55636b"))[#sub] }
]

// 产出节点：该项检查吐出来的东西
#let out(title, sub, hue) = block(
  width: 78pt, inset: (x: 4.5pt, y: 5pt), radius: 4pt,
  fill: white, stroke: 1pt + hue.line,
)[
  #set text(size: 7.2pt)
  #set par(leading: 0.5em)
  #text(weight: "bold", fill: hue.fg)[#title]
  #linebreak()
  #text(size: 6.2pt, fill: rgb("#55636b"))[#sub]
]

#card(
  num: "28",
  title: "同一份几何，三种问法：DRC / LVS / PEX",
  sub: "one geometry, three questions",
  foot: [前两个只回答「对不对」——输出是离散的违例；第三个回答「多少」——输出是连续的 R、C。DRC / LVS 没干净就提取，等于给一个造不出来、或接错了的电路算 RC],
)[
  #scale(94%, reflow: true)[
    #diagram(
      ..fstyle,
      spacing: (7pt, 22pt),
      node-stroke: 0.9pt + line-c,
      node-fill: soft,
      edge-stroke: 1pt + teal,

      node((0, 0), n("版图几何", "01", sub: "GDSII · 规则 · 工艺", hue: hues.ink), name: <geo>),
      node((1, 0), n("DRC", "02", sub: "形状能不能造", hue: hues.amber), name: <drc>),
      node((2, 0), n("LVS", "03", sub: "连接对不对", hue: hues.blue), name: <lvs>),
      node((3, 0), n("PEX", "04", sub: "等于多少 R / C", hue: hues.teal), name: <pex>),
      node((4, 0), n("签核", "05", sub: "STA·功耗·SI·EM", hue: hues.violet), name: <sgn>),

      node((1, 1), out("违例清单", [min W · S · 密度 · 天线], hues.amber), name: <o-drc>),
      node((2, 1), out("差异报告", [短路 · 开路 · 器件不符], hues.blue), name: <o-lvs>),
      node((3, 1), out("SPEF", [每根网的 R、C、耦合 C], hues.teal), name: <o-pex>),

      node((0, 2), n("改版图", "06", sub: "改完重跑 DRC·LVS", hue: hues.ink), name: <fix>),

      edge(<geo>, <drc>, stroke: 1.2pt + hues.amber.line),
      edge(<drc>, <lvs>, [#text(size: 6.4pt, fill: hues.blue.fg)[干净]],
        stroke: 1.2pt + hues.blue.line),
      edge(<lvs>, <pex>, [#text(size: 6.4pt, fill: hues.teal.fg)[干净]],
        stroke: 1.2pt + hues.teal.line),
      edge(<pex>, <sgn>, stroke: 1.2pt + hues.violet.line),

      edge(<drc>, <o-drc>, stroke: (paint: hues.amber.line, thickness: 0.8pt, dash: "dashed")),
      edge(<lvs>, <o-lvs>, stroke: (paint: hues.blue.line, thickness: 0.8pt, dash: "dashed")),
      edge(<pex>, <o-pex>, stroke: (paint: hues.teal.line, thickness: 0.8pt, dash: "dashed")),

      // 回路：两条违例各走一行，互不压线，汇到「改版图」后回到几何
      edge(
        <o-drc>, (1, 2), (0.45, 2), <fix>,
        "->",
        stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
        corner-radius: 5pt,
        text(size: 6.2pt, fill: danger)[有违例],
      ),
      edge(
        <o-lvs>, (2, 2.4), (0.6, 2.4), <fix>,
        "->",
        stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
        corner-radius: 5pt,
        text(size: 6.2pt, fill: danger)[对不上],
      ),
      edge(
        <fix>, (0, 1), <geo>,
        "->",
        stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
        corner-radius: 5pt,
        text(size: 6.2pt, fill: danger)[重跑],
      ),
    )
  ]
]

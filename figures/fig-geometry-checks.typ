#import "@preview/fletcher:0.6.0" as f: diagram, node, edge
#import "style.typ": fstyle
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, danger, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let w = 70pt

// 主干节点：编号胶囊 + 标题 + 副标题
#let n(title, badge, sub: none, accent: false) = block(
  width: w, inset: (x: 5pt, y: 5.5pt), radius: 4pt,
  fill: if accent { rgb("#d9eaee") } else { soft },
  stroke: if accent { 1.2pt + teal } else { 0.9pt + line-c },
)[
  #set text(size: 7.6pt)
  #set par(leading: 0.5em)
  #box(fill: teal, inset: (x: 3pt, y: 1pt), radius: 5pt,
    text(size: 5.6pt, fill: white, weight: "bold")[#badge])
  #linebreak()
  #text(weight: "bold", fill: if accent { teal } else { ink })[#title]
  #if sub != none { linebreak(); text(size: 6.2pt, fill: muted)[#sub] }
]

// 产出节点：该项检查吐出来的东西
#let out(title, sub) = block(
  width: 76pt, inset: (x: 4pt, y: 5pt), radius: 4pt,
  fill: white, stroke: 0.8pt + line-c,
)[
  #set text(size: 7.2pt)
  #set par(leading: 0.5em)
  #text(weight: "bold", fill: teal-2)[#title]
  #linebreak()
  #text(size: 6.2pt, fill: muted)[#sub]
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
    spacing: (6pt, 22pt),
    node-stroke: 0.9pt + line-c,
    node-fill: soft,
    edge-stroke: 1pt + teal,

    node((0, 0), n("版图几何", "01", sub: "GDSII · 规则 · 工艺"), name: <geo>),
    node((1, 0), n("DRC", "02", sub: "形状能不能造"), name: <drc>),
    node((2, 0), n("LVS", "03", sub: "连接对不对"), name: <lvs>),
    node((3, 0), n("PEX", "04", sub: "等于多少 R / C"), name: <pex>),
    node((4, 0), n("签核", "05", sub: "STA·功耗·SI·EM", accent: true), name: <sgn>),

    node((1, 1), out("违例清单", [min W · S · 密度 · 天线]), name: <o-drc>),
    node((2, 1), out("差异报告", [短路 · 开路 · 器件不符]), name: <o-lvs>),
    node((3, 1), out("SPEF", [每根网的 R、C、耦合 C]), name: <o-pex>),

    node((0, 2), n("改版图", "06", sub: "改完重跑 DRC·LVS", accent: false), name: <fix>),

    edge(<geo>, <drc>),
    edge(<drc>, <lvs>, [#text(size: 6.4pt, fill: teal)[干净]]),
    edge(<lvs>, <pex>, [#text(size: 6.4pt, fill: teal)[干净]]),
    edge(<pex>, <sgn>),

    edge(<drc>, <o-drc>, stroke: (paint: teal-2, thickness: 0.7pt, dash: "dashed")),
    edge(<lvs>, <o-lvs>, stroke: (paint: teal-2, thickness: 0.7pt, dash: "dashed")),
    edge(<pex>, <o-pex>, stroke: (paint: teal-2, thickness: 0.7pt, dash: "dashed")),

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

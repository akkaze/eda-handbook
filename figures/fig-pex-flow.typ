#import "@preview/fletcher:0.6.0" as f: diagram, node, edge
#import "style.typ": fstyle
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, danger, blue, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let w = 48pt

#let n(title, badge: none, sub: none, accent: false) = block(
  width: w, inset: (x: 6pt, y: 6.5pt), radius: 4pt,
  fill: if accent { rgb("#d9eaee") } else { soft },
  stroke: if accent { 1.2pt + teal } else { 0.9pt + line-c },
)[
  #set text(size: 7.5pt)
  #set par(leading: 0.5em)
  #if badge != none {
    box(fill: teal, inset: (x: 3.5pt, y: 1pt), radius: 5pt,
      text(size: 6pt, fill: white, weight: "bold")[#badge])
    linebreak()
  }
  #text(weight: "bold", fill: if accent { teal } else { ink })[#title]
  #if sub != none { linebreak(); text(size: 6.5pt, fill: muted)[#sub] }
]

#card(
  num: "26",
  title: "寄生提取在流程中的位置",
  sub: "where PEX sits",
  foot: [提取只负责把「多长、多宽、离邻居多远」翻译成 R、C、耦合 C；几何一变，上一轮的 SPEF 就过期],
)[
  #diagram(
    ..fstyle,
    spacing: (5pt, 26pt),
    node-stroke: 0.9pt + line-c,
    node-fill: soft,
    edge-stroke: 1pt + teal,

    node((0, 0), n("综合", badge: "01"), name: <syn>),
    node((1, 0), n("布局", badge: "02"), name: <pla>),
    node((2, 0), n("CTS", badge: "03"), name: <cts>),
    node((3, 0), n("布线", badge: "04"), name: <rte>),
    node((4, 0), n("寄生提取", sub: "05 · PEX", accent: true), name: <pex>),

    node((4, 1), n("签核", sub: "STA", badge: "06"), name: <sta>),
    node((5, 1), n("功耗", badge: "07"), name: <pwr>),
    node((6, 1), n("SI", badge: "08"), name: <si>),

    node((6, 2), n("EM-IR", badge: "09"), name: <em>),
    node((3, 2), n("几何变了", sub: "→ 重跑"), name: <rerun>),
    node((0, 2), n("ECO 修复", sub: "DRC·fill"), name: <eco>),

    edge(<syn>, <pla>),
    edge(<pla>, <cts>),
    edge(<cts>, <rte>),
    edge(<rte>, <pex>),
    edge(<pex>, <sta>),
    edge(<sta>, <pwr>),
    edge(<pwr>, <si>),
    edge(<si>, <em>),
    edge(<em>, <eco>, [红项打回], stroke: 1pt + danger, marks: "->"),
    edge(<eco>, <rerun>, [几何变了], stroke: 1pt + danger, marks: "->"),
    edge(<rerun>, <rte>, [重跑提取], stroke: 1pt + danger, marks: "->"),
  )
]

#import "@preview/fletcher:0.6.0" as f: diagram, node, edge
#import "style.typ": fstyle
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, danger, blue, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let w = 48pt

#let tones = (
  plain: (bg: soft, line: line-c, fg: ink, badge: teal),
  accent: (bg: rgb("#d9eaee"), line: teal, fg: teal, badge: teal),
  violet: (bg: rgb("#f1edfa"), line: rgb("#6b4fa0"), fg: rgb("#553a91"), badge: rgb("#6b4fa0")),
  rose: (bg: rgb("#fdeeec"), line: danger, fg: rgb("#a33124"), badge: danger),
)

#let n(title, badge: none, sub: none, tone: "plain") = {
  let t = tones.at(tone)
  block(
    width: w, inset: (x: 6pt, y: 6.5pt), radius: 4pt,
    fill: t.bg,
    stroke: if tone == "plain" { 0.9pt + line-c } else { 1.1pt + t.line },
  )[
    #set text(size: 7.5pt)
    #set par(leading: 0.5em)
    #if badge != none {
      box(fill: t.badge, inset: (x: 3.5pt, y: 1pt), radius: 5pt,
        text(size: 6pt, fill: white, weight: "bold")[#badge])
      linebreak()
    }
    #text(weight: "bold", fill: t.fg)[#title]
    #if sub != none { linebreak(); text(size: 6.5pt, fill: muted)[#sub] }
  ]
}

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
    node((4, 0), n("寄生提取", sub: "05 · PEX", tone: "accent"), name: <pex>),

    node((4, 1), n("签核", sub: "STA", badge: "06", tone: "violet"), name: <sta>),
    node((5, 1), n("功耗", badge: "07", tone: "violet"), name: <pwr>),
    node((6, 1), n("SI", badge: "08", tone: "violet"), name: <si>),

    node((6, 2), n("EM-IR", badge: "09", tone: "violet"), name: <em>),
    node((3, 2), n("几何变了", sub: "→ 重跑", tone: "rose"), name: <rerun>),
    node((0, 2), n("ECO 修复", sub: "DRC·fill", tone: "rose"), name: <eco>),

    edge(<syn>, <pla>),
    edge(<pla>, <cts>),
    edge(<cts>, <rte>),
    edge(<rte>, <pex>),
    edge(<pex>, <sta>),
    edge(<sta>, <pwr>),
    edge(<pwr>, <si>),
    edge(<si>, <em>),
    edge(<em>, (6, 3), (0, 3), <eco>, [红项打回], stroke: 1pt + danger, corner-radius: 5pt,
      marks: "->"),
    edge(<eco>, <rerun>, [几何变了], stroke: 1pt + danger, marks: "->"),
    edge(<rerun>, <rte>, [重跑提取], stroke: 1pt + danger, marks: "->"),
  )
]

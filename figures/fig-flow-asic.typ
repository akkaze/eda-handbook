#import "@preview/fletcher:0.6.0" as f: diagram, node, edge
#import "style.typ": fstyle
#import "schematic.typ": card, teal, ink, soft, line-c, muted, danger, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let w = 42pt

#let n(title, badge, sub: none, accent: false) = block(
  width: w,
  inset: (x: 5pt, y: 6pt),
  radius: 4pt,
  fill: if accent { rgb("#d9eaee") } else { soft },
  stroke: if accent { 1.2pt + teal } else { 0.9pt + line-c },
)[
  #set text(size: 7.5pt)
  #set par(leading: 0.5em)
  #box(
    fill: teal,
    inset: (x: 3pt, y: 1pt),
    radius: 5pt,
    text(size: 5.6pt, fill: white, weight: "bold")[#badge],
  )
  #linebreak()
  #text(weight: "bold", fill: ink)[#title]
  #if sub != none {
    linebreak()
    text(size: 6.2pt, fill: muted)[#sub]
  }
]

#card(
  num: "04",
  title: "ASIC 全流程：一条主干，三条回路",
  sub: "main line + 3 reworks",
  foot: [箭头往回指不是画错了：每换一次更准的模型（估计线长 → 真实拓扑 → 真实 RC），就可能要把上一步重做],
)[
  #scale(88%, reflow: true)[
    #diagram(
    ..fstyle,
    spacing: (4pt, 46pt),
    node-stroke: 0.9pt + line-c,
    node-fill: soft,
    edge-stroke: 1pt + teal,

    node((0, 0), n("RTL", "01", sub: "Verilog"), name: <rtl>),
    node((1, 0), n("仿真", "02", sub: "iverilog"), name: <sim>),
    node((2, 0), n("综合", "03", sub: "Yosys"), name: <syn>),
    node((3, 0), n("布局规划", "04", sub: "floorplan"), name: <flp>),
    node((4, 0), n("布局", "05", sub: "OpenROAD"), name: <plc>),
    node((5, 0), n("CTS", "06", sub: "clock"), name: <cts>),
    node((6, 0), n("布线", "07", sub: "router"), name: <rte>),
    node((7, 0), n("签核", "08", sub: "DRC·LVS"), name: <sgn>),
    node((8, 0), n("GDSII", "09", sub: "tapeout", accent: true), name: <gds>),

    edge(<rtl>, <sim>),
    edge(<sim>, <syn>),
    edge(<syn>, <flp>),
    edge(<flp>, <plc>),
    edge(<plc>, <cts>),
    edge(<cts>, <rte>),
    edge(<rte>, <sgn>),
    edge(<sgn>, <gds>),

    // 三条回路：① ② 走下方，③ 走上方，避免相互交叉
    edge(
      <plc>, (4, 0.5), (2, 0.5), <syn>,
      "->",
      stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
      corner-radius: 5pt,
      label-sep: 2.5pt,
      text(size: 6.4pt, fill: danger)[① 约束 · 策略],
    ),
    edge(
      <rte>, (6, 1.1), (4, 1.1), <plc>,
      "->",
      stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
      corner-radius: 5pt,
      label-sep: 2.5pt,
      text(size: 6.4pt, fill: danger)[② 拥塞 · DRC → 降利用率],
    ),
    edge(
      <sgn>, (7, -0.5), (5, -0.5), <cts>,
      "->",
      stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
      corner-radius: 5pt,
      label-sep: 2.5pt,
      text(size: 6.4pt, fill: danger)[③ 真实 RC → 重做 CTS],
    ),
  )
  ]
]

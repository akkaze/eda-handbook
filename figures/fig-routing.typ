#import "style.typ": fstyle, fcard, diagram, node, edge
#import "schematic.typ": card, teal, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "13",
  title: "布线的三级",
  sub: "routing stages",
  foot: [全局布线只给大致路径，详细布线才定轨道与通孔；DRC 不过就拆线重布（rip-up and reroute）],
)[
  #scale(68%, reflow: true)[
    #diagram(
      ..fstyle,
      spacing: 34pt,
      node((0, 0), fcard("Pins / pads", badge: "01", width: 120pt), name: <r1>),
      node((1, 0), fcard("Global routing", sub: "gcell graph, rough path", badge: "02", width: 150pt), name: <r2>),
      node((2, 0), fcard("Detailed routing", sub: "exact tracks and vias", badge: "03", width: 150pt), name: <r3>),
      node((3, 0), fcard("DRC check", sub: "KLayout deck", badge: "04", width: 120pt), name: <r4>),

      edge(<r1>, <r2>, "->"),
      edge(<r2>, <r3>, "->", label: text(size: 7pt, fill: muted)[guides]),
      edge(<r3>, <r4>, "->"),

      edge(<r4>, <r3>, "->",
        stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
        label: text(size: 6.5pt, fill: danger)[rip-up \ reroute]),
    )
  ]
]

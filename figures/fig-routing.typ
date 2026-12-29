#import "style.typ": *

#set page(width: 680pt, height: auto, margin: 16pt, fill: white)

#diagram(
  ..fstyle,
  node((0, 0), fcard("Pins / pads", width: 120pt), name: <r1>),
  node((1, 0), fcard("Global routing", sub: "gcell graph, rough path", width: 150pt), name: <r2>),
  node((2, 0), fcard("Detailed routing", sub: "exact tracks and vias", width: 150pt), name: <r3>),
  node((3, 0), fcard("DRC check", sub: "KLayout deck", width: 120pt), name: <r4>),

  edge(<r1>, <r2>, "->"),
  edge(<r2>, <r3>, "->", label: text(size: 7pt, fill: muted)[guides]),
  edge(<r3>, <r4>, "->"),

  edge(<r4>, <r3>, "->",
    stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
    label: text(size: 7pt, fill: danger)[rip-up and reroute]),
)

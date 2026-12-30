#import "@preview/circuiteria:0.2.1"
#import "@preview/cetz:0.3.4": draw
#import "schematic.typ": card, teal, ink, soft, line-c, muted, blue, danger, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "02",
  title: "一条时序路径",
  sub: "setup 检查",
  foot: [$T >= t_("clk" arrow.r "q") + t_1 + t_2 + t_("setup")$，x1、x2 是别的扇入，不影响这条路径的延迟],
)[
  #scale(150%, reflow: true)[
    #circuiteria.circuit({
      import circuiteria: *
      let g = 1.1pt + teal
      let p = line-c + 1pt

      element.block(x: 0.5, y: 3.6, w: 1.8, h: 1.7, id: "ff1", name: [DFF],
        fill: soft, stroke: g,
        ports: (west: ((id: "d"),), east: ((id: "q"),), south: ((id: "clk"),)))

      gates.gate-and(x: 3.7, y: (from: "ff1-port-q", to: "in0"), w: 1.2, h: 1.5, id: "g1", inputs: 2,
        fill: white, stroke: g)
      gates.gate-and(x: 5.9, y: (from: "g1-port-out", to: "in0"), w: 1.2, h: 1.5,
        id: "g2", inputs: 2, fill: white, stroke: g)

      element.block(x: 8.3, y: (from: "g2-port-out", to: "d"), w: 1.8, h: 1.7, id: "ff2",
        name: [DFF], fill: soft, stroke: g,
        ports: (west: ((id: "d"),), east: ((id: "q"),), south: ((id: "clk"),)))

      wire.wire("wq", ("ff1-port-q", "g1-port-in0"))
      wire.wire("wn1", ("g1-port-out", "g2-port-in0"))
      wire.wire("wd2", ("g2-port-out", "ff2-port-d"))

      wire.stub("g1-port-in1", "west", name: "x1", vertical: false)
      wire.stub("g2-port-in1", "west", name: "x2", vertical: false)
      wire.stub("ff1-port-clk", "south", name: "clk", vertical: true)
      wire.stub("ff2-port-clk", "south", name: "clk", vertical: true)
      wire.stub("ff2-port-q", "east", name: "q", vertical: false)

      draw.content(("ff1-port-q", 50%, "g1-port-in0"), anchor: "south", padding: 2pt,
        text(size: 7.5pt, fill: blue)[$t_("clk" arrow.r "q")$])
      draw.content(("g1-port-out", 50%, "g2-port-in0"), anchor: "south", padding: 2pt,
        text(size: 7.5pt, fill: teal)[$t_1$])
      draw.content(("g2-port-out", 50%, "ff2-port-d"), anchor: "south", padding: 2pt,
        text(size: 7.5pt, fill: teal)[$t_2$])
    })
  ]
]

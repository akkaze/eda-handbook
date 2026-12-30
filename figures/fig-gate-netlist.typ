#import "@preview/circuiteria:0.2.1"
#import "@preview/cetz:0.3.4": draw
#import "schematic.typ": card, teal, ink, soft, line-c, muted, blue, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "01",
  title: "门级网表",
  sub: "y = (a & b) | (~c & d)",
  foot: [3 个 nand2 + 1 个 inv + 1 个 dfxtp。中间节点 n1、n2 是综合新造的，RTL 里并不存在。],
)[
  #scale(145%, reflow: true)[
  #circuiteria.circuit({
    import circuiteria: *
    let g = 1.1pt + teal
    let p = line-c + 1pt

    gates.gate-nand(x: 6.5, y: 3.2, w: 1.1, h: 3.0, id: "n3", inputs: 2, fill: white, stroke: g)
    element.block(x: 8.5, y: (from: "n3-port-out", to: "d"), w: 1.9, h: 1.6, id: "ff",
      name: [dfxtp], fill: soft, stroke: g,
      ports: (west: ((id: "d"),), east: ((id: "q"),), south: ((id: "clk"),)))

    gates.gate-nand(x: 2.0, y: (from: "n3-port-in1", to: "out"), w: 1.1, h: 2.0,
      id: "n1", inputs: 2, fill: white, stroke: g)
    gates.gate-nand(x: 4.6, y: (from: "n3-port-in0", to: "out"), w: 1.1, h: 2.0,
      id: "n2", inputs: 2, fill: white, stroke: g)
    gates.gate-not(x: 2.0, y: (from: "n2-port-in0", to: "out"), w: 0.95, h: 0.9,
      id: "inv", fill: white, stroke: g)

    wire.stub("n1-port-in1", "west", name: "a", vertical: false)
    wire.stub("n1-port-in0", "west", name: "b", vertical: false)
    wire.stub("inv-port-in0", "west", name: "c", vertical: false)
    wire.stub("n2-port-in1", "west", name: "d", vertical: false)
    wire.wire("wci", ("inv-port-out", "n2-port-in0"))
    wire.wire("wn1", ("n1-port-out", "n3-port-in1"))
    wire.wire("wn2", ("n2-port-out", "n3-port-in0"))
    wire.wire("wy", ("n3-port-out", "ff-port-d"))
    wire.wire("wq", ("ff-port-q", (rel: (1.0, 0), to: "ff-port-q")))
    wire.stub("ff-port-clk", "south", name: "clk", vertical: true)

    draw.content(("n3-port-out", 58%, "ff-port-d"), anchor: "south", padding: 1.5pt,
      text(size: 8.5pt, fill: teal)[y])
    draw.content(("ff-port-q", 60%, (rel: (1.0, 0), to: "ff-port-q")), anchor: "south", padding: 1.5pt,
      text(size: 8.5pt, fill: ink)[q])
    draw.content(("n1-port-out", 50%, "n3-port-in1"), anchor: "south", padding: 1.5pt,
      text(size: 6.5pt, fill: muted)[n1])
    draw.content(("n2-port-out", 50%, "n3-port-in0"), anchor: "south", padding: 1.5pt,
      text(size: 6.5pt, fill: muted)[n2])
  })
  ]
]

#import "@preview/circuiteria:0.2.1"
#import "@preview/cetz:0.3.4": draw
#import "schematic.typ": card, teal, ink, soft, line-c, muted, blue, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "03",
  title: "一个 CLB tile 的内部",
  sub: "tile (2,3)",
  foot: [蓝色小方块是 PIP（可编程开关）；LUT4 与 DFF 合起来是一个 BEL，它们的状态就是比特流里那几位],
)[
  #scale(150%, reflow: true)[
    #circuiteria.circuit({
      import circuiteria: *
      let g = 1.1pt + teal
      let p = line-c + 1pt

      element.block(x: 0, y: 0, w: 9.6, h: 6.4, id: "tile", name: [],
        fill: white, stroke: 0.9pt + line-c)

      element.block(x: 1.7, y: 1.3, w: 2.1, h: 3.0, id: "lut", name: [LUT4],
        fill: soft, stroke: g,
        ports: (west: ((id: "i0"), (id: "i1"), (id: "i2"), (id: "i3")),
                east: ((id: "o"),)))

      element.block(x: 4.7, y: (from: "lut-port-o", to: "d"), w: 1.8, h: 1.8, id: "ff",
        name: [DFF], fill: soft, stroke: g,
        ports: (west: ((id: "d"),), east: ((id: "q"),), south: ((id: "clk"),)))

      element.block(x: 0.55, y: (from: "lut-port-i0", to: "e"), w: 0.75, h: 0.75, id: "pi",
        name: [], fill: white, stroke: 1pt + blue,
        ports: (west: ((id: "w"),), east: ((id: "e"),)))
      element.block(x: 7.3, y: (from: "ff-port-q", to: "w"), w: 0.75, h: 0.75, id: "po",
        name: [], fill: white, stroke: 1pt + blue,
        ports: (west: ((id: "w"),), east: ((id: "e"),)))

      wire.wire("wl", ("lut-port-o", "ff-port-d"))
      wire.wire("wp1", ("pi-port-e", "lut-port-i0"))
      wire.wire("wp2", ("ff-port-q", "po-port-w"))

      wire.stub("pi-port-w", "west", name: "track_A", vertical: false)
      wire.stub("lut-port-i1", "west", name: "track_B", vertical: false)
      wire.stub("lut-port-i2", "west", name: "track_C", vertical: false)
      wire.stub("lut-port-i3", "west", name: "track_D", vertical: false)
      wire.stub("po-port-e", "east", name: "track_Y", vertical: false)
      wire.stub("ff-port-clk", "south", name: "clk", vertical: true)

      draw.content(("lut-port-o", 50%, "ff-port-d"), anchor: "south", padding: 2pt,
        text(size: 7pt, fill: muted)[n])
    })
  ]
]

#import "@preview/circuiteria:0.2.1"
#import "@preview/cetz:0.3.4": draw

#set page(width: auto, height: auto, margin: 0.6cm, fill: white)
#set text(font: ("DejaVu Sans", "Noto Sans CJK SC"), size: 9pt, fill: rgb("#1b2a30"))

#let ink = rgb("#1b2a30")
#let teal = rgb("#0f5b6b")
#let soft = rgb("#eef5f7")
#let line = rgb("#9db8c0")
#let muted = rgb("#6a737d")
#let blue = rgb("#2f6fd0")

#circuiteria.circuit({
  import circuiteria: *
  let g = 1.1pt + teal
  let p = line + 1pt

  // tile 边界
  element.block(x: 0, y: 0, w: 9.6, h: 6.4, id: "tile", name: [],
    fill: white, stroke: 0.9pt + line)

  // LUT4：四个输入来自布线轨道，一个输出
  element.block(x: 1.7, y: 1.3, w: 2.1, h: 3.0, id: "lut", name: [LUT4],
    fill: soft, stroke: g,
    ports: (west: ((id: "i0"), (id: "i1"), (id: "i2"), (id: "i3")),
            east: ((id: "o"),)))

  // 触发器
  element.block(x: 4.7, y: (from: "lut-port-o", to: "d"), w: 1.8, h: 1.8, id: "ff",
    name: [DFF], fill: soft, stroke: g,
    ports: (west: ((id: "d"),), east: ((id: "q"),), south: ((id: "clk"),)))

  // 两个可编程开关
  element.block(x: 0.55, y: (from: "lut-port-i0", to: "e"), w: 0.75, h: 0.75, id: "pi",
    name: [], fill: white, stroke: 0.9pt + blue,
    ports: (west: ((id: "w"),), east: ((id: "e"),)))
  element.block(x: 7.3, y: (from: "ff-port-q", to: "w"), w: 0.75, h: 0.75, id: "po",
    name: [], fill: white, stroke: 0.9pt + blue,
    ports: (west: ((id: "w"),), east: ((id: "e"),)))

  // BEL 内部连线
  wire.wire("wl", ("lut-port-o", "ff-port-d"))
  wire.wire("wp1", ("pi-port-e", "lut-port-i0"))
  wire.wire("wp2", ("ff-port-q", "po-port-w"))

  // 连到 tile 外的轨道
  wire.stub("pi-port-w", "west", name: "track_A", vertical: false)
  wire.stub("lut-port-i1", "west", name: "track_B", vertical: false)
  wire.stub("lut-port-i2", "west", name: "track_C", vertical: false)
  wire.stub("lut-port-i3", "west", name: "track_D", vertical: false)
  wire.stub("po-port-e", "east", name: "track_Y", vertical: false)
  wire.stub("ff-port-clk", "south", name: "clk", vertical: true)

  // 标注
  draw.content((0.15, 6.25), anchor: "north-west", padding: 2pt,
    text(size: 8.5pt, fill: teal)[tile (2,3) · CLB])
  draw.content(("lut-port-o", 50%, "ff-port-d"), anchor: "south", padding: 2pt,
    text(size: 7pt, fill: muted)[n])
})

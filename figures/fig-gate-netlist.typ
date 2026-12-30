#import "@preview/circuiteria:0.2.1"
#import "@preview/cetz:0.3.4": draw

#set page(width: auto, height: auto, margin: 0.6cm, fill: white)
#set text(font: ("DejaVu Sans", "Noto Sans CJK SC"), size: 9pt, fill: rgb("#1b2a30"))

#let ink = rgb("#1b2a30")
#let teal = rgb("#0f5b6b")
#let soft = rgb("#eef5f7")
#let line = rgb("#9db8c0")
#let muted = rgb("#6a737d")

#circuiteria.circuit({
  import circuiteria: *
  let g = 1.1pt + teal
  let p = line + 1pt

  // 先放汇合点：n3 的输出 y 要送进寄存器
  gates.gate-nand(x: 5.6, y: 3.2, w: 1.1, h: 3.0, id: "n3", inputs: 2, fill: white, stroke: g)
  element.block(x: 7.6, y: (from: "n3-port-out", to: "d"), w: 1.4, h: 1.6, id: "ff",
    name: [dfxtp], fill: soft, stroke: g,
    ports: (west: ((id: "d"),), east: ((id: "q"),), south: ((id: "clk"),)))

  // 第一级：两路 nand，输出分别对齐 n3 的两个输入
  gates.gate-nand(x: 2.0, y: (from: "n3-port-in1", to: "out"), w: 1.1, h: 2.0,
    id: "n1", inputs: 2, fill: white, stroke: g)
  gates.gate-nand(x: 3.7, y: (from: "n3-port-in0", to: "out"), w: 1.1, h: 2.0,
    id: "n2", inputs: 2, fill: white, stroke: g)
  gates.gate-not(x: 2.0, y: (from: "n2-port-in0", to: "out"), w: 0.95, h: 0.9,
    id: "inv", fill: white, stroke: g)

  // 连线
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

  // 线上标注：用「起点, 比例, 终点」定位，避免压到方块
  draw.content(("n3-port-out", 55%, "ff-port-d"), anchor: "south", padding: 1.5pt,
    text(size: 8.5pt, fill: teal)[y])
  draw.content(("ff-port-q", 60%, (rel: (1.0, 0), to: "ff-port-q")), anchor: "south", padding: 1.5pt,
    text(size: 8.5pt, fill: ink)[q])
  draw.content(("n1-port-out", 50%, "n3-port-in1"), anchor: "south", padding: 1.5pt,
    text(size: 6.5pt, fill: muted)[n1])
  draw.content(("n2-port-out", 50%, "n3-port-in0"), anchor: "south", padding: 1.5pt,
    text(size: 6.5pt, fill: muted)[n2])
})

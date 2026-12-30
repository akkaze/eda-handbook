#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "18",
  title: "两种布线空间",
  sub: "ASIC vs FPGA",
  foot: [差别是结构性的：ASIC 在空地上画线，FPGA 在已经画满的板上找一条不撞车的路，容量多为 1],
)[
  #scale(62%, reflow: true)[
    // 图 8：和 ASIC 布线对比
    #canvas(length: 1pt, {
      // 左：ASIC（连续空间里的 Steiner 树）
      panel(24, 120, 356, 260, "ASIC — continuous space")
      let pins = ((70, 200), (140, 310), (250, 250), (330, 330), (300, 180))
      let root = (196, 258)
      draw.line(root, (70, 200), stroke: 1.6pt + teal)
      draw.line(root, (140, 310), stroke: 1.6pt + teal)
      draw.line(root, (250, 250), stroke: 1.6pt + teal)
      draw.line(root, (330, 330), stroke: 1.6pt + teal)
      draw.line(root, (300, 180), stroke: 1.6pt + teal)
      for p in pins {
        draw.circle(p, radius: 4.2, fill: ink, stroke: white)
      }
      draw.circle(root, radius: 3.4, fill: teal, stroke: white)
      draw.content((40, 146), anchor: "west",
        text(font: body-font, size: 8.2pt, fill: ink)[free geometry, many metal layers])
      draw.content((40, 130), anchor: "west",
        text(font: body-font, size: 8.2pt, fill: muted)[objective: wirelength and RC])

      // 右：FPGA（离散资源图，容量 1）
      panel(404, 120, 352, 260, "FPGA — discrete resource graph")
      draw.content((416, 344), anchor: "west",
        text(font: body-font, size: 7.8pt, fill: muted)[wires and pips already exist, capacity mostly 1])

      let x0 = 440
      let y0 = 150
      let st = 44
      for i in range(7) {
        for j in range(5) {
          draw.circle((x0 + i * st, y0 + j * st), radius: 3, fill: line-c, stroke: none)
        }
      }
      // 被别的网线占掉的边（灰色）
      let blocked = (((2, 2), (3, 2)), ((3, 2), (4, 2)), ((4, 2), (5, 2)), ((5, 2), (5, 3)))
      for (a, b) in blocked {
        draw.line((x0 + a.at(0) * st, y0 + a.at(1) * st), (x0 + b.at(0) * st, y0 + b.at(1) * st),
          stroke: 2.6pt + muted)
      }
      // 被迫绕行的路径
      let path = ((0, 2), (1, 2), (1, 3), (1, 4), (2, 4), (3, 4), (4, 4), (4, 3), (5, 3), (6, 3))
      for i in range(path.len() - 1) {
        draw.line((x0 + path.at(i).at(0) * st, y0 + path.at(i).at(1) * st),
          (x0 + path.at(i + 1).at(0) * st, y0 + path.at(i + 1).at(1) * st),
          stroke: 2.2pt + danger)
      }
      draw.content((x0 - 16, y0 + 2 * st - 4), anchor: "east", text(font: mono-font, size: 7.5pt, fill: muted)[S])
      draw.content((x0 + 6 * st + 14, y0 + 3 * st - 4), anchor: "west", text(font: mono-font, size: 7.5pt, fill: muted)[T])

      // 底部对比
      draw.content((24, 96), anchor: "west",
        text(font: body-font, size: 8.5pt, fill: ink)[ASIC: draw lines on empty ground, just do not crowd.])
      draw.content((24, 72), anchor: "west",
        text(font: body-font, size: 8.5pt, fill: ink)[FPGA: every piece on a fully drawn board must find a route that hits nothing.])
    })
  ]
]

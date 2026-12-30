#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "21",
  title: "溢出量怎么收敛",
  sub: "convergence curve",
  foot: [overflow 先掉得快、然后爬行、还可能反弹；μ 太小要很多轮，太大就冲过头],
)[
  #scale(68%, reflow: true)[
    // 图 5：迭代收敛慢——代价要一轮一轮涨上去
    #canvas(length: 1pt, {
      let ox = 96
      let oy = 84
      let w = 540
      let h = 250
      let maxv = 20
      let pts = (20, 14, 9, 6, 4.5, 3.5, 3.0, 3.6)
      let px(i) = ox + i * (w / 7)
      let py(v) = oy + v / maxv * h

      // 网格与轴
      for k in (5, 10, 15, 20) {
        draw.line((ox, py(k)), (ox + w, py(k)), stroke: 0.5pt + line-c)
        draw.content((ox - 10, py(k)), anchor: "east",
          text(font: mono-font, size: 7.5pt, fill: muted)[#k])
      }
      draw.line((ox, oy), (ox + w + 20, oy), stroke: 0.9pt + muted,
        mark: (end: "stealth", fill: muted, scale: 0.45, width: 0.7pt))
      draw.line((ox, oy), (ox, oy + h + 20), stroke: 0.9pt + muted,
        mark: (end: "stealth", fill: muted, scale: 0.45, width: 0.7pt))
      draw.content((ox - 10, oy + h + 34), anchor: "east",
        text(font: body-font, size: 8.5pt, fill: ink)[Σ overflow])
      draw.content((ox + w + 6, oy - 18), anchor: "east",
        text(font: body-font, size: 8.5pt, fill: ink)[iteration])

      for i in range(8) {
        draw.content((px(i), oy - 18), anchor: "mid",
          text(font: mono-font, size: 7.5pt, fill: muted)[#i])
      }

      // 曲线
      for i in range(7) {
        draw.line((px(i), py(pts.at(i))), (px(i + 1), py(pts.at(i + 1))),
          stroke: 2pt + teal)
      }
      for i in range(8) {
        draw.circle((px(i), py(pts.at(i))), radius: 3.4, fill: teal, stroke: white)
      }

      // 末段回升
      draw.line((px(6), py(3.0)), (px(7), py(3.6)), stroke: 2pt + danger)
      draw.circle((px(7), py(3.6)), radius: 4, fill: danger, stroke: white)

      arrow((px(5.1), py(9)), (px(6.2), py(9)), color: muted, thickness: 0.8)
      draw.content((px(5.65), py(9) + 12), anchor: "mid",
        text(font: body-font, size: 7.5pt, fill: muted)[small μ: many rounds])

      draw.content((px(7), py(3.6) - 18), anchor: "east",
        text(font: body-font, size: 7.5pt, fill: danger)[large μ: overshoot])

      note(96, 352, "Costs are raised a little per round so nets actually feel the price; raise too fast and nets flee into new conflicts.", 7.8)
    })
  ]
]

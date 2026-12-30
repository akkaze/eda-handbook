#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "22",
  title: "A* 的搜索空间",
  sub: "A* open set",
  foot: [最坏情况 O(|E_graph|)：拥塞区里每条绕行都像可行，open set 就炸开了],
)[
  #scale(60%, reflow: true)[
    // 图 4：A* 的搜索空间——拥塞区里到处都要试
    #canvas(length: 1pt, {
      // 左：空旷区
      panel(24, 90, 350, 280, "open region")
      let gx = (56, 120, 184, 248, 312)
      let gy = (200, 260, 320)
      for x in gx {
        draw.line((x, 150), (x, 330), stroke: 0.6pt + line-c)
      }
      for y in gy {
        draw.line((40, y), (330, y), stroke: 0.6pt + line-c)
      }
      draw.line((56, 200), (312, 200), stroke: 2pt + teal)
      for x in gx {
        draw.circle((x, 200), radius: 4, fill: teal, stroke: white)
      }
      draw.content((40, 170), anchor: "west", text(font: mono-font, size: 8pt, fill: muted)[S])
      draw.content((318, 170), anchor: "east", text(font: mono-font, size: 8pt, fill: muted)[T])
      draw.content((56, 118), anchor: "west",
        text(font: body-font, size: 8.5pt, fill: ink)[heuristic points at T — few nodes expanded])

      // 右：拥塞区
      panel(400, 90, 356, 280, "congested region")
      let nx = 432
      let ny = 150
      let step = 52
      // 网格点
      for i in range(7) {
        for j in range(4) {
          draw.circle((nx + i * step, ny + j * step), radius: 3.4, fill: line-c, stroke: none)
        }
      }
      // 被扩展的节点（深色高亮）
      let hot = ((0, 1), (1, 1), (2, 1), (1, 2), (2, 2), (3, 2), (2, 3), (3, 3), (4, 3), (3, 1), (4, 1), (5, 2))
      for (i, j) in hot {
        draw.circle((nx + i * step, ny + j * step), radius: 5.4, fill: danger, stroke: white)
      }
      draw.content((nx - 16, ny + step - 4), anchor: "east", text(font: mono-font, size: 8pt, fill: muted)[S])
      draw.content((nx + 6 * step + 14, ny + 3 * step - 4), anchor: "west", text(font: mono-font, size: 8pt, fill: muted)[T])
      draw.content((432, 118), anchor: "west",
        text(font: body-font, size: 8.5pt, fill: ink)[every detour looks plausible — the open set explodes])

      // 底部
      draw.rect((24, 22), (756, 74), radius: 4, fill: soft, stroke: (paint: line-c, thickness: 0.8))
      draw.content((40, 56), anchor: "west",
        text(font: mono-font, size: 9pt, fill: ink)[worst case O(|E_graph|)])
      draw.content((40, 36), anchor: "west",
        text(font: body-font, size: 8pt, fill: muted)[A single net may visit a large part of the resource graph, and congestion makes the expansion wider, not deeper.])
    })
  ]
]

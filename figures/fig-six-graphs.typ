#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "16",
  title: "布线器的六张图",
  sub: "six graphs",
  foot: [图名是常见叫法，不同工具会换名，但分层方式一致：结构、位置、资源、时序、跨域、模块边界],
)[
  #scale(65%, reflow: true)[
    // 图 C：六类图，一个目标
    #canvas(length: 1pt, {
      let items = (
        ("①", "AIG", "与或非图：综合后的逻辑结构"),
        ("②", "布局网线超图", "节点是单元，边是一条网线连多个引脚"),
        ("③", "RoutingGraph", "节点是 wire，边是 pip，容量有限"),
        ("④", "TimingGraph", "节点是引脚，边是时序弧"),
        ("⑤", "CDC 图", "跨时钟域路径清单"),
        ("⑥", "IP 依赖图", "模块之间的黑盒与接口约束"),
      )
      for (i, it) in items.enumerate() {
        let y = 424 - i * 64
        draw.rect((30, y), (520, y + 50), radius: 4, fill: soft, stroke: (paint: line-c, thickness: 0.9))
        draw.content((46, y + 30), anchor: "west",
          text(font: body-font, size: 9.5pt, fill: teal, weight: "bold")[#it.at(0)])
        draw.content((72, y + 32), anchor: "west",
          text(font: body-font, size: 9pt, weight: "bold")[#it.at(1)])
        draw.content((72, y + 14), anchor: "west",
          text(font: body-font, size: 7.5pt, fill: muted)[#it.at(2)])
      }

      // 右侧反馈回环
      draw.line((520, 150), (560, 150), stroke: 1pt + danger, dash: "dashed")
      draw.line((560, 150), (560, 400), stroke: 1pt + danger, dash: "dashed",
        mark: (end: "stealth", fill: danger, scale: 0.5, width: 0.8pt))
      draw.line((560, 400), (520, 400), stroke: 1pt + danger, dash: "dashed")
      draw.content((590, 275), anchor: "center", angle: 90deg,
        text(font: body-font, size: 8pt, fill: danger)[WNS 与关键路径反馈到布局与布线])

      // 底部结论
      draw.rect((30, 22), (730, 92), radius: 4, fill: soft,
        stroke: (paint: teal, thickness: 0.8))
      draw.content((46, 74), anchor: "west",
        text(font: mono-font, size: 8.5pt, fill: teal)[cost(n) = base(n) · (1 + α · overuse(n)) · (1 + history(n))])
      draw.content((46, 48), anchor: "west",
        text(font: body-font, size: 8pt, fill: ink)[六张图各管一段：结构、位置、资源、时序、跨域、模块边界。布线只直接读 ③，但被 ② 和 ④ 牵着走。])
    })
  ]
]

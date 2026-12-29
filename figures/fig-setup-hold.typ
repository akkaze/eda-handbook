#import "style.typ": *

// 坐标已翻转为 y 向上（350 - y）
#fig(780, 350, {
  draw.rect((180, 98), (260, 164), fill: danger.transparentize(88%), stroke: none)
  draw.rect((260, 98), (320, 164), fill: blue.transparentize(86%), stroke: none)

  // 时钟：上升沿在 100 / 260 / 420 / 580
  draw.line(
    (60, 230), (100, 230), (100, 270), (180, 270), (180, 230), (260, 230), (260, 270),
    (340, 270), (340, 230), (420, 230), (420, 270), (500, 270), (500, 230), (580, 230),
    (580, 270), (660, 270), (660, 230), (720, 230),
    stroke: 1.4pt + teal,
  )
  // 数据：180 处变化，500 处再变
  draw.line((60, 150), (180, 150), (180, 112), (500, 112), (500, 150), (720, 150), stroke: 1.4pt + teal)

  draw.line((180, 190), (180, 88), stroke: (paint: danger, thickness: 0.9pt, dash: "dashed"))
  draw.line((260, 300), (260, 88), stroke: (paint: teal, thickness: 0.9pt, dash: "dashed"))
  draw.line((320, 190), (320, 88), stroke: (paint: blue, thickness: 0.9pt, dash: "dashed"))

  draw.line((180, 98), (180, 88), stroke: 0.9pt + danger)
  draw.line((260, 98), (260, 88), stroke: 0.9pt + teal)
  draw.line((320, 98), (320, 88), stroke: 0.9pt + blue)
  tag(220, 76, "Tsetup", danger, 7.5)
  tag(290, 76, "Thold", blue, 7.5)

  draw.content((34, 250), anchor: "east", text(font: sans, size: 9pt, weight: "bold", fill: ink)[CLK])
  draw.content((34, 131), anchor: "east", text(font: sans, size: 9pt, weight: "bold", fill: ink)[D])
  draw.circle((260, 270), radius: 3.2, fill: teal, stroke: none)
  tag(300, 284, "active clock edge", teal, 7.5)

  draw.line((60, 50), (726, 50), stroke: 0.8pt + rgb("#9b9b9b"),
    mark: (end: "stealth", fill: rgb("#9b9b9b"), scale: 0.45, width: 0.7pt))

  note(60, 10, "setup violation = data arrived too late", 8.5, danger)
  note(320, 10, "hold violation = data changed too soon", 8.5, blue)
})

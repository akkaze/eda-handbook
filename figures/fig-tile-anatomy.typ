#import "style.typ": *

// 图 A：一个 tile 就是一个房间
#fig(740, 440, {
  // 外框
  draw.rect((30, 74), (520, 412), radius: 8, fill: rgb("#f7fbfc"),
    stroke: (paint: teal, thickness: 1.2))
  draw.content((46, 396), anchor: "west",
    text(font: sans, size: 10pt, weight: "bold", fill: teal)[tile (2,3) · CLB])

  // 两个 BEL
  draw.rect((60, 300), (250, 372), radius: 4, fill: white, stroke: (paint: line-c, thickness: 0.9))
  draw.content((155, 352), anchor: "mid", text(font: sans, size: 9pt, weight: "bold")[lc0_lut])
  draw.content((155, 330), anchor: "mid", text(font: mono, size: 7.5pt, fill: muted)[A / O])

  draw.rect((290, 300), (480, 372), radius: 4, fill: white, stroke: (paint: line-c, thickness: 0.9))
  draw.content((385, 352), anchor: "mid", text(font: sans, size: 9pt, weight: "bold")[lc0_ff])
  draw.content((385, 330), anchor: "mid", text(font: mono, size: 7.5pt, fill: muted)[D / Q])

  // WIRE
  let wires = ("lut0_in", "lut0_out", "ff_d", "ff_q", "track_a", "track_b")
  for (i, w) in wires.enumerate() {
    let y = 270 - i * 16
    draw.line((60, y), (480, y), stroke: 1.4pt + rgb("#7fa3ad"))
    draw.content((66, y + 5), anchor: "west",
      text(font: mono, size: 6.5pt, fill: rgb("#5b7c86"))[#w])
  }
  draw.content((480, 158), anchor: "east",
    text(font: sans, size: 7.5pt, fill: muted)[6 根并行 WIRE])

  // PIP 开关
  draw.rect((60, 96), (250, 146), radius: 4, fill: white, stroke: (paint: line-c, thickness: 0.9))
  draw.content((68, 134), anchor: "west",
    text(font: sans, size: 8pt, weight: "bold")[PIP 开关])
  for i in range(3) {
    let x = 96 + i * 52
    draw.line((x, 116), (x + 26, 116), stroke: 1.6pt + teal)
    draw.line((x + 4, 110), (x + 26, 122), stroke: 1.6pt + teal)
    draw.circle((x, 116), radius: 2.2, fill: teal, stroke: none)
  }

  // 配置位图
  draw.rect((290, 96), (480, 146), radius: 4, fill: white, stroke: (paint: line-c, thickness: 0.9))
  for i in range(4) {
    for j in range(3) {
      draw.rect((300 + i * 20, 104 + j * 12), (316 + i * 20, 114 + j * 12), radius: 1,
        fill: if calc.rem(i + j, 3) == 0 { teal } else { rgb("#dfe9ec") }, stroke: none)
    }
  }
  draw.content((392, 132), anchor: "west",
    text(font: sans, size: 7.5pt, fill: muted)[每格 = 1 ConfigBit])

  // 右侧图例
  draw.content((548, 396), anchor: "west",
    text(font: sans, size: 9pt, weight: "bold")[一个 tile 里有四层东西])
  let legend = (
    ("BEL", "可编程逻辑块：查表、触发器"),
    ("WIRE", "预置导线，位置固定"),
    ("PIP", "可编程开关，把两根线接起来"),
    ("ConfigBit", "决定开关通断的比特"),
  )
  for (i, l) in legend.enumerate() {
    let y = 352 - i * 56
    draw.content((548, y), anchor: "west",
      text(font: mono, size: 8pt, fill: teal)[#l.at(0)])
    draw.content((548, y - 16), anchor: "west",
      text(font: sans, size: 8pt, fill: ink)[#l.at(1)])
  }

  note(30, 44, "布局决定 tile 的内容与位置，布线决定 WIRE 与 PIP 的通断；ConfigBit 是最终写进芯片的那层。", 8)
})

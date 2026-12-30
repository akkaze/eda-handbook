// 手绘示意图的统一外观：顶部色带 + 主体 + 注脚条。
// 只负责版式与配色，电路本体仍交给 circuiteria / cetz 绘制。

#let ink = rgb("#152a33")
#let teal = rgb("#0f5b6b")
#let teal-2 = rgb("#2f7f8f")
#let soft = rgb("#eef5f7")
#let line-c = rgb("#cddadf")
#let muted = rgb("#6a737d")
#let danger = rgb("#c0392b")
#let blue = rgb("#2f6fd0")

#let body-font = ("DejaVu Sans", "Noto Sans CJK SC")
#let mono-font = ("DejaVu Sans Mono", "Noto Sans Mono CJK SC")

// num：两位编号；title：中文主标题；sub：右侧小字；foot：底部注脚（可为内容块）
#let card(num: none, title: none, sub: none, foot: none, pad: 13pt, body) = block(
  width: 100%,
  radius: 10pt,
  clip: true,
  stroke: 0.8pt + line-c,
  fill: white,
)[
  #block(width: 100%, fill: teal, inset: (x: 13pt, y: 7.5pt))[
    #grid(
      columns: (1fr, auto),
      align: (left + horizon, right + horizon),
      [
        #if num != none {
          text(font: mono-font, size: 8pt, fill: rgb("#a7cdd6"), weight: "bold")[#num]
          h(9pt)
        }
        #if title != none {
          text(font: body-font, size: 10.5pt, fill: white, weight: "bold")[#title]
        }
      ],
      if sub != none { text(font: body-font, size: 8pt, fill: rgb("#bcd9df"))[#sub] },
    )
  ]
  #block(width: 100%, inset: pad, align(center)[#body])
  #if foot != none {
    block(width: 100%)[
      #line(length: 100%, stroke: 0.8pt + line-c)
      #block(width: 100%, fill: soft, inset: (x: 13pt, y: 6.5pt))[
        #text(font: body-font, size: 8pt, fill: muted)[#foot]
      ]
    ]
  }
]

// 图内小徽章：编号胶囊
#let badge(n, fill: teal) = box(
  radius: 999pt, fill: fill, inset: (x: 5pt, y: 1.5pt),
  text(font: mono-font, size: 7pt, fill: white, weight: "bold")[#n]
)

// 配色常量，供各图统一取用
#let tones = (
  gate: (stroke: 1.1pt + teal, fill: white),
  block: (stroke: 1pt + teal, fill: soft),
  wire: 1.1pt + ink,
  switch: (stroke: 1pt + blue, fill: white),
  note: muted,
)

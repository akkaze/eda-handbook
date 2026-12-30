#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "20",
  title: "第一遍就几百秒",
  sub: "measured, not estimated",
  foot: [总量 ≈ 网数 × 单次搜索代价 × 迭代轮数；这里只是第一遍，后面的拆线重布还要往上加],
)[
  #scale(57%, reflow: true)[
    // 图 6：reticle 实测——第一遍就几百秒
    #canvas(length: 1pt, {
      // 左上：553 秒
      ncard(40, 268, 300, 82, "553 s", sub: "first 5,000 nets · first pass", tone: "accent", size: 22)
      draw.content((40, 246), anchor: "west",
        text(font: body-font, size: 8pt, fill: muted)[a full design is usually tens of thousands of nets])
      draw.content((40, 228), anchor: "west",
        text(font: body-font, size: 8pt, fill: muted)[so the first pass alone runs into thousands of seconds])

      // 右下：时间构成
      draw.content((380, 350), anchor: "west",
        text(font: body-font, size: 8.5pt, weight: "bold", fill: ink)[where the time goes])

      let rows = (
        ("A* search", 60, teal, "~60%"),
        ("cost update", 20, teal-2, "~20%"),
        ("rip-up / queue", 15, blue, "~15%"),
        ("other", 5, muted, "~5%"),
      )
      let unit = 4.2
      for (i, r) in rows.enumerate() {
        let y = 300 - i * 44
        draw.content((380, y + 12), anchor: "west",
          text(font: body-font, size: 8.5pt, fill: ink)[#r.at(0)])
        draw.rect((500, y), (500 + r.at(1) * unit, y + 22), radius: 2,
          fill: r.at(2), stroke: none)
        draw.content((508 + r.at(1) * unit, y + 12), anchor: "west",
          text(font: mono-font, size: 7.5pt, fill: muted)[#r.at(3)])
      }

      note(40, 150, "Reticle, Xilinx 7 series. Conceptual split of a single pass;", 8.2)
      note(40, 132, "the following rip-up rounds add more on top.", 8.2)

      draw.rect((40, 26), (740, 104), radius: 4, fill: soft,
        stroke: (paint: teal, thickness: 0.8))
      draw.content((56, 84), anchor: "west",
        text(font: body-font, size: 8.5pt, fill: ink)[Total routing time ≈ nets × search cost per net × iterations])
      draw.content((56, 58), anchor: "west",
        text(font: mono-font, size: 8pt, fill: teal)[tens of thousands × hundreds of ms × several rounds])
    })
  ]
]

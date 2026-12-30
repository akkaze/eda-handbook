#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "17",
  title: "拆线重布三轮",
  sub: "rip-up rounds",
  foot: [同一条通道，三轮之后才干净：每轮只把超容的边变贵，最贵的那根线先改道],
)[
  #scale(63%, reflow: true)[
    // 图 D：拆线重布的三轮
    #canvas(length: 1pt, {
      let rounds = (
        ("轮 0", "cap = 2", "usage = 3", "over = 1", "三根线挤进 n5", danger),
        ("轮 1", "cap = 2", "usage = 3", "over = 1", "加价：p = 1 + γ · over", blue),
        ("轮 2", "cap = 2", "usage = 2", "over = 0", "e2 改走 n7，冲突消失", teal),
      )
      for (i, r) in rounds.enumerate() {
        let x = 30 + i * 250
        draw.rect((x, 196), (x + 220, 372), radius: 5, fill: white,
          stroke: (paint: line-c, thickness: 0.9))
        draw.content((x + 14, 350), anchor: "west",
          text(font: body-font, size: 9pt, weight: "bold", fill: r.at(5))[#r.at(0)])
        for (j, s) in (r.at(1), r.at(2), r.at(3)).enumerate() {
          draw.content((x + 14, 326 - j * 18), anchor: "west",
            text(font: mono-font, size: 7.5pt, fill: muted)[#s])
        }

        // 占用条
        for k in range(2) {
          draw.rect((x + 14, 250 - k * 26), (x + 150, 268 - k * 26), radius: 2,
            fill: soft, stroke: none)
        }
        let used = if i == 2 { 2 } else { 3 }
        for k in range(used) {
          let bar = k
          draw.rect((x + 14 + bar * 46, 250), (x + 56 + bar * 46, 268), radius: 2,
            fill: if k >= 2 { danger } else { teal }, stroke: none)
        }
        draw.content((x + 14, 232), anchor: "west",
          text(font: mono-font, size: 6.8pt, fill: muted)[n5])
        if i == 2 {
          draw.rect((x + 14, 224), (x + 56, 242), radius: 2, fill: teal, stroke: none)
          draw.content((x + 64, 232), anchor: "west",
            text(font: mono-font, size: 6.8pt, fill: teal)[n7])
        }

        draw.content((x + 14, 214), anchor: "west",
          text(font: body-font, size: 7.5pt, fill: ink)[#r.at(4)])

        if i < 2 {
          arrow((x + 220, 284), (x + 250, 284))
        }
      }

      note(30, 160, "每轮只做一件事：把超容的边变贵，让最贵的那根线先改道。", 8)
      draw.rect((30, 26), (750, 138), radius: 4, fill: soft,
        stroke: (paint: teal, thickness: 0.8))
      draw.content((46, 112), anchor: "west",
        text(font: mono-font, size: 8.5pt, fill: teal)[p(n) = 1 + γ · over(n)      cost = (base + history) × p])
      draw.content((46, 84), anchor: "west",
        text(font: body-font, size: 8pt, fill: ink)[over 归零才算收敛；刚归零的边仍背着历史代价，否则下一轮又会被抢回去。])
      draw.content((46, 58), anchor: "west",
        text(font: body-font, size: 8pt, fill: muted)[这就是为什么"看起来只差一点"的设计，往往还要再跑好几轮。])
    })
  ]
]

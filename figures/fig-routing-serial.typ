#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "24",
  title: "一次只布一根线",
  sub: "one net at a time",
  foot: [串行的根本原因：后一根线只能看见前一根线留下的代价，同时布就会抢同一条 wire],
)[
  #scale(63%, reflow: true)[
    // 图 2：协商拥塞的串行本质——只能一根一根来
    #canvas(length: 1pt, {
      let steps = (
        ("place e1", "A* search", "soft"),
        ("update costs", "penalties", "ghost"),
        ("place e2", "A* search", "soft"),
        ("update costs", "penalties", "ghost"),
        ("place e3", "A* search", "soft"),
      )
      for (i, s) in steps.enumerate() {
        let x = 40 + i * 145
        ncard(x, 210, 118, 66, s.at(0), sub: s.at(1), size: 9,
          tone: if s.at(2) == "ghost" { "ghost" } else { "card" })
        if i < 4 {
          arrow((x + 118, 243), (x + 145, 243))
        }
      }
      draw.content((762, 236), anchor: "east",
        text(font: body-font, size: 12pt, fill: muted)[…])

      // 时间轴
      draw.line((40, 190), (740, 190), stroke: 0.8pt + muted,
        mark: (end: "stealth", fill: muted, scale: 0.45, width: 0.7pt))
      draw.content((40, 174), anchor: "west", text(font: body-font, size: 8pt, fill: muted)[time])
      draw.content((740, 174), anchor: "east",
        text(font: mono-font, size: 7.5pt, fill: muted)[serial, in-order])

      // 因果标注
      elbow(((99, 210), (99, 150), (244, 150), (244, 210)), color: danger, dashed: true)
      draw.content((171, 136), anchor: "mid",
        text(font: body-font, size: 8pt, fill: danger)[e1's path decides what e2 can afford])

      note(40, 96, "Parallelising the loop breaks the mechanism: two nets routed at the same instant", 8.3)
      note(40, 78, "cannot see each other's choice, so both may claim the same wire.", 8.3)
      note(40, 48, "The short-term memory of costs is what makes negotiation converge —", 8.3, ink)
      note(40, 30, "and also what makes it hard to parallelise.", 8.3, ink)
    })
  ]
]

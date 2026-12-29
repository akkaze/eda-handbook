#import "style.typ": *

// 图 2：协商拥塞的串行本质——只能一根一根来
#fig(780, 380, {
  draw.content((40, 330), anchor: "west",
    text(font: sans, size: 9pt, weight: "bold", fill: ink)[one iteration — one net at a time])

  let steps = (
    ("place e1", "A* search", "soft"),
    ("update costs", "penalties", "ghost"),
    ("place e2", "A* search", "soft"),
    ("update costs", "penalties", "ghost"),
    ("place e3", "A* search", "soft"),
  )
  for (i, s) in steps.enumerate() {
    let x = 40 + i * 145
    card(x, 210, 118, 66, s.at(0), sub: s.at(1), size: 9,
      tone: if s.at(2) == "ghost" { "ghost" } else { "card" })
    if i < 4 {
      arrow((x + 118, 243), (x + 145, 243))
    }
  }
  draw.content((762, 236), anchor: "east",
    text(font: sans, size: 12pt, fill: muted)[…])

  // 时间轴
  draw.line((40, 190), (740, 190), stroke: 0.8pt + rgb("#9b9b9b"),
    mark: (end: "stealth", fill: rgb("#9b9b9b"), scale: 0.45, width: 0.7pt))
  draw.content((40, 174), anchor: "west", text(font: sans, size: 8pt, fill: muted)[time])
  draw.content((740, 174), anchor: "east",
    text(font: mono, size: 7.5pt, fill: muted)[serial, in-order])

  // 因果标注
  elbow(((99, 210), (99, 150), (244, 150), (244, 210)), color: danger, dashed: true)
  draw.content((171, 136), anchor: "mid",
    text(font: sans, size: 8pt, fill: danger)[e1's path decides what e2 can afford])

  note(40, 96, "Parallelising the loop breaks the mechanism: two nets routed at the same instant", 8.3)
  note(40, 78, "cannot see each other's choice, so both may claim the same wire.", 8.3)
  note(40, 48, "The short-term memory of costs is what makes negotiation converge —", 8.3, ink)
  note(40, 30, "and also what makes it hard to parallelise.", 8.3, ink)
})

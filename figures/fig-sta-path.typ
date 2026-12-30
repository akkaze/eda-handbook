#import "@preview/cetz:0.3.4": canvas, draw
#import "style.typ": panel, card as ncard, arrow, elbow, tag, note, codecard, meas
#import "schematic.typ": card, teal, teal-2, ink, soft, line-c, muted, blue, danger, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#card(
  num: "11",
  title: "时序路径与 slack",
  sub: "setup slack",
  foot: [arrival 是时钟沿经 FF1 和组合逻辑走到 FF2 的 D 端；required 由下一个时钟沿、skew、setup 决定],
)[
  #scale(55%, reflow: true)[
    // 坐标已翻转为 y 向上（320 - y）
    #canvas(length: 1pt, {
      ncard(30, 202, 120, 52, "Launch", sub: "clock source", size: 9.5)
      ncard(200, 202, 110, 52, "FF1", sub: "CK → Q", size: 10)
      ncard(360, 202, 150, 52, "Logic", sub: "cells + wires", size: 10)
      ncard(560, 202, 110, 52, "FF2", sub: "D", size: 10)
      ncard(720, 202, 120, 52, "Capture", sub: "same clock edge", size: 9.5)

      arrow((150, 228), (200, 228))
      arrow((310, 228), (360, 228))
      tag(335, 240, "Tclk2q", muted, 7)
      arrow((510, 228), (560, 228))
      tag(535, 240, "Tlogic", muted, 7)
      arrow((720, 228), (670, 228))
      tag(695, 240, "Tskew", muted, 7)

      draw.rect((30, 32), (850, 160), radius: 5, fill: soft, stroke: (paint: line-c, thickness: 0.8))
      draw.content((46, 136), anchor: "west", text(font: mono-font, size: 8.5pt, fill: ink)[arrival  = Tclk2q + Tlogic])
      draw.content((46, 110), anchor: "west", text(font: mono-font, size: 8.5pt, fill: ink)[required = Tperiod + Tskew − Tsetup])
      draw.content((46, 76), anchor: "west", text(font: mono-font, size: 9pt, weight: "bold", fill: teal)[slack    = required − arrival   ≥ 0 means timing met])
    })
  ]
]

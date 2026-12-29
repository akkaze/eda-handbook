#import "style.typ": *

// 坐标已翻转为 y 向上（320 - y）
#fig(880, 320, {
  card(30, 202, 120, 52, "Launch", sub: "clock source", size: 9.5)
  card(200, 202, 110, 52, "FF1", sub: "CK → Q", size: 10)
  card(360, 202, 150, 52, "Logic", sub: "cells + wires", size: 10)
  card(560, 202, 110, 52, "FF2", sub: "D", size: 10)
  card(720, 202, 120, 52, "Capture", sub: "same clock edge", size: 9.5)

  arrow((150, 228), (200, 228))
  arrow((310, 228), (360, 228))
  tag(335, 240, "Tclk2q", muted, 7)
  arrow((510, 228), (560, 228))
  tag(535, 240, "Tlogic", muted, 7)
  arrow((720, 228), (670, 228))
  tag(695, 240, "Tskew", muted, 7)

  draw.rect((30, 32), (850, 160), radius: 5, fill: softer, stroke: (paint: line-c, thickness: 0.8))
  draw.content((46, 136), anchor: "west", text(font: mono, size: 8.5pt, fill: ink)[arrival  = Tclk2q + Tlogic])
  draw.content((46, 110), anchor: "west", text(font: mono, size: 8.5pt, fill: ink)[required = Tperiod + Tskew − Tsetup])
  draw.content((46, 76), anchor: "west", text(font: mono, size: 9pt, weight: "bold", fill: teal)[slack    = required − arrival   ≥ 0 means timing met])
})

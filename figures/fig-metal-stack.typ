#import "@preview/mesa:0.5.1" as semi
#import "@preview/cetz:0.3.4": canvas, draw
#import "schematic.typ": card, teal, ink, soft, line-c, muted, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let edge-c = rgb("#26343a")
#let metal-c = rgb("#5f9caa")
#let ild-c = rgb("#eef5f7")
#let sub-c = rgb("#d3dde1")

#let palette = (
  substrate: ((fill: sub-c, stroke: 0.55pt + edge-c),),
  dielectric: (
    (fill: ild-c, stroke: 0.55pt + edge-c),
    (fill: rgb("#f7fafb"), stroke: 0.55pt + edge-c),
  ),
  metal: (
    (fill: rgb("#93bcc7"), stroke: 0.55pt + edge-c),
    (fill: metal-c, stroke: 0.55pt + edge-c),
    (fill: rgb("#2f7f8f"), stroke: 0.55pt + edge-c),
  ),
)

#let sample = {
  import semi: layer
  layer("si", thickness: 18, material: "substrate", label: [Si 衬底])
  layer("ild0", thickness: 8, material: "dielectric", label: [ILD])
  layer("m1", thickness: 5, material: "metal", label: [M1])
  layer("ild1", thickness: 9, material: "dielectric", label: [ILD])
  layer("m2", thickness: 7, material: "metal", label: [M2])
  layer("ild2", thickness: 11, material: "dielectric", label: [ILD])
  layer("m3", thickness: 10, material: "metal", label: [M3])
  layer("pass", thickness: 5, material: "dielectric", label: [钝化层])
}

#let dim(a, b, label, shift: (0, 0)) = {
  draw.line(a, b, stroke: (paint: teal, thickness: 0.6pt), mark: (start: "|", end: "|"))
  draw.content((
    (a.at(0) + b.at(0)) / 2 + shift.at(0),
    (a.at(1) + b.at(1)) / 2 + shift.at(1),
  ), text(size: 6.8pt, fill: teal)[#label])
}

#card(
  num: "27",
  title: "金属层堆叠，以及 RC 来自哪几个尺寸",
  sub: "stack × cross-section",
  foot: [R 由 W、T 决定（越宽越厚越小）；对地电容由 H 决定，耦合电容由 S 决定（越远越小）。布线器选的层、宽、间距，就是这三条式子的全部输入],
)[
  #grid(
    columns: (1fr, 1fr),
    column-gutter: 8pt,
    align: top,
    [
      #align(center)[
        #semi.layer-stack(
          sample,
          size: (64, 42),
          camera: (azimuth: 28deg, elevation: 18deg),
          shading: "flat",
          palette: palette,
        )
      ]
    ],
    [
      #canvas(length: 1pt, {
        // 衬底
        draw.rect((0, 0), (196, 12), fill: sub-c, stroke: 0.6pt + edge-c)
        // 层间介质
        draw.rect((0, 12), (196, 120), fill: ild-c, stroke: 0.6pt + edge-c)
        // 两根同层金属线：W = 宽度，S = 间距，T = 厚度
        draw.rect((40, 56), (100, 74), fill: metal-c, stroke: 0.6pt + edge-c)
        draw.rect((120, 56), (180, 74), fill: metal-c, stroke: 0.6pt + edge-c)

        // 尺寸标注
        dim((40, 46), (100, 46), [W])
        dim((100, 46), (120, 46), [S])
        dim((32, 56), (32, 74), [T], shift: (-7, 0))
        dim((190, 74), (190, 120), [H], shift: (-8, 0))

        draw.content((70, 65), text(size: 6.8pt, fill: white, weight: "bold")[M2])
        draw.content((150, 65), text(size: 6.8pt, fill: white, weight: "bold")[M2])
        draw.content((10, 104), anchor: "west", text(size: 6.8pt, fill: muted)[ILD])
        draw.content((10, 6), anchor: "west", text(size: 6.8pt, fill: muted)[衬底])
      })
    ],
  )
]

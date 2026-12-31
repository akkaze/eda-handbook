#import "style.typ": fstyle, diagram, node, edge
#import "schematic.typ": card, teal, ink, soft, line-c, muted, danger, blue, body-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let w = 62pt

#let n(title, badge, sub: none, fill: soft, stroke: line-c) = block(
  width: w, inset: (x: 4.5pt, y: 4.5pt), radius: 4pt,
  fill: fill, stroke: 1pt + stroke,
)[
  #set text(size: 7.4pt)
  #set par(leading: 0.45em)
  #box(fill: teal, inset: (x: 3pt, y: 0.8pt), radius: 5pt,
    text(size: 5.4pt, fill: white, weight: "bold")[#badge])
  #linebreak()
  #text(weight: "bold")[#title]
  #if sub != none { linebreak(); text(size: 6.2pt, fill: rgb("#55636b"))[#sub] }
]

#card(
  num: "31",
  title: "签核的先后顺序",
  sub: "signoff order",
  foot: [两处不能调换：Fill 必须在提取之前（否则报告描述的是另一份版图），LEC 必须在 DRC 与 LVS 之后（它证明的是最终这份网表）],
)[
  #scale(90%, reflow: true)[
    #diagram(
      ..fstyle,
      spacing: (18pt, 26pt),
      node-stroke: 0.9pt + line-c,
      node-fill: soft,
      edge-stroke: 1.1pt + teal,

      node((0, 0), n("布线完成", "01"), name: <rt>),
      node((1, 0), n("Fill / Decap", "02", sub: "几何冻结"), name: <fill>),
      node((2, 0), n("RCX / PEX", "03", sub: "按 RC corner"), name: <rcx>),
      node((3, 0), n("SPEF", "04", sub: "寄生反标"), name: <spef>),

      node((0, 1), n("签核 STA", "05", sub: "MCMM"), name: <sta>),
      node((1, 1), n("SI", "06", sub: "串扰与噪声"), name: <si>),
      node((2, 1), n("功耗", "07"), name: <pw>),
      node((3, 1), n("IR Drop", "08", sub: "静态 / 动态"), name: <ir>),
      node((4, 1), n("EM", "09", sub: "电迁移"), name: <em>),

      node((2, 2), n("ECO", "10", sub: "buffer / 加宽", fill: white, stroke: danger), name: <eco>),
      node((4, 2), n("电学全绿", "11", sub: "才进物理侧", fill: white, stroke: blue), name: <pass>),

      node((4, 3), n("GDSII 流出", "12"), name: <gds>),
      node((3, 3), n("XOR", "13", sub: "两版比对"), name: <xor>),
      node((2, 3), n("天线", "14", sub: "天线比"), name: <ant>),
      node((1, 3), n("DRC", "15", sub: "零违例"), name: <drc>),
      node((0, 3), n("LVS", "16", sub: "图同构"), name: <lvs>),

      node((0, 4), n("ERC / PERC", "17", sub: "电连接"), name: <erc>),
      node((1, 4), n("LEC", "18", sub: "形式化等价"), name: <lec>),
      node((2, 4), n("DFM / Yield", "19", sub: "良率"), name: <dfm>),
      node((3, 4), n("人工复核", "20", sub: "Tapeout checklist"), name: <man>),
      node((4, 4), n("Tapeout", "21", sub: "送厂"), name: <out>),

      edge(<rt>, <fill>, "->"),
      edge(<fill>, <rcx>, "->"),
      edge(<rcx>, <spef>, "->"),
      edge(<spef>, (0, 0.52), <sta>, "->", corner-radius: 5pt),

      edge(<sta>, <si>, "->"),
      edge(<si>, <pw>, "->"),
      edge(<pw>, <ir>, "->"),
      edge(<ir>, <em>, "->"),

      edge(<ir>, <eco>, "->",
        stroke: (paint: danger, thickness: 1pt, dash: "dashed"),
        label: text(size: 6.6pt, fill: danger)[任一项红]),
      edge(<em>, <pass>, "->"),

      edge(<pass>, <gds>, "->"),
      edge(<gds>, <xor>, "->"),
      edge(<xor>, <ant>, "->"),
      edge(<ant>, <drc>, "->"),
      edge(<drc>, <lvs>, "->"),

      edge(<lvs>, <erc>, "->"),
      edge(<erc>, <lec>, "->"),
      edge(<lec>, <dfm>, "->"),
      edge(<dfm>, <man>, "->"),
      edge(<man>, <out>, "->"),
    )
  ]
]

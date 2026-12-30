#import "@preview/cetz:0.3.4": canvas, draw
#import "schematic.typ": card, teal, ink, soft, line-c, muted, body-font, mono-font

#set page(width: 18cm, height: auto, margin: 0.45cm, fill: white)
#set text(font: body-font, size: 9pt, fill: ink)

#let blue = rgb("#2f6fd0")
#let red = rgb("#c0392b")

// 一条「能力」：方块标记 + 结论 + 依据
#let bullet(x, y, title, sub, c) = {
  draw.rect((x, y - 2.6), (x + 5.2, y + 2.6), radius: 1, fill: c, stroke: none)
  draw.content((x + 11, y + 4.4), anchor: "west",
    text(size: 6.9pt, weight: "bold", fill: ink)[#title])
  draw.content((x + 11, y - 5), anchor: "west",
    text(size: 6.1pt, fill: rgb("#55636b"))[#sub])
}

// 共用层的一个能力块
#let chip(x, y, w, h, title, sub) = {
  draw.rect((x, y), (x + w, y + h), radius: 3.5, fill: white, stroke: 0.9pt + line-c)
  draw.content((x + w / 2, y + h - 12), anchor: "mid",
    text(size: 6.8pt, weight: "bold", fill: ink)[#title])
  draw.content((x + w / 2, y + 8.5), anchor: "mid",
    text(font: mono-font, size: 5.9pt, fill: muted)[#sub])
}

#card(
  num: "30",
  title: "布局布线的分工",
  sub: "shared core · FPGA picks · ASIC builds",
  foot: [共用的是算法，分叉的是资源模型：FPGA 的资源出厂即固定，只能在里面选路；ASIC 的资源要到这一轮布线才画出来。],
)[
  #canvas(length: 1pt, {
    // ---------- 上：两套流程共用的一套骨架 ----------
    draw.rect((10, 232), (430, 314), radius: 5, fill: soft, stroke: 0.9pt + teal)

    draw.content((22, 303), anchor: "west",
      text(size: 8.6pt, weight: "bold", fill: teal)[共用骨架])
    draw.content((78, 303), anchor: "west",
      text(size: 6.6pt, fill: muted)[同一个带时序约束的加权线长最小化，同一套求解套路])

    chip(22, 246, 74, 40, "网表超图", "cell · net · pin")
    chip(102.5, 246, 74, 40, "加权线长", "HPWL → Qx = b")
    chip(183, 246, 74, 40, "A* 协商布线", "history cost")
    chip(263.5, 246, 74, 40, "合法化", "spread → legalize")
    chip(344, 246, 74, 40, "时序权重", "W(e) = 1 + αΣc²")

    // ---------- 分叉 ----------
    draw.line((220, 230), (116, 212), stroke: 1.2pt + blue,
      mark: (end: "stealth", fill: blue, scale: 0.55))
    draw.line((220, 230), (324, 212), stroke: 1.2pt + red,
      mark: (end: "stealth", fill: red, scale: 0.55))
    draw.content((220, 217), anchor: "mid",
      text(size: 6.6pt, fill: muted)[资源从哪来？])

    // ---------- 左下：FPGA 只做选择 ----------
    draw.rect((10, 26), (218, 204), radius: 5, fill: rgb("#eaf1fb"), stroke: 0.9pt + blue)
    draw.content((22, 190), anchor: "west",
      text(size: 8.2pt, weight: "bold", fill: blue)[FPGA：在给定迷宫里选路])
    draw.line((22, 182), (206, 182), stroke: 0.8pt + rgb("#b9cdea"))

    bullet(22, 168, "Bel / Wire / Pip 出厂即固定", "放置是选槽位，不是算坐标", blue)
    bullet(22, 141, "wire 容量恒为 1", "占不到就去拆别人的树", blue)
    bullet(22, 114, "没有 sizing / buffer / CTS / DRC", "单元尺寸、时钟树都不是变量", blue)
    bullet(22, 87, "时钟走预置全局网络", "skew 由架构给定，不可 balance", blue)
    bullet(22, 60, "可调旋钮只剩 U 与 RTL", "利用率一高，延迟就翻倍", blue)

    // ---------- 右下：ASIC 现场生成 ----------
    draw.rect((222, 26), (430, 204), radius: 5, fill: rgb("#fbeeec"), stroke: 0.9pt + red)
    draw.content((234, 190), anchor: "west",
      text(size: 8.2pt, weight: "bold", fill: red)[ASIC：一边选路一边铺迷宫])
    draw.line((234, 182), (418, 182), stroke: 0.8pt + rgb("#ecc9c4"))

    bullet(234, 168, "连续坐标 + row/site 合法化", "位置是几何，要 snap 到 site", red)
    bullet(234, 141, "track 容量由层数决定", "拥塞了还能加 metal layer", red)
    bullet(234, 114, "sizing / buffer / CTS 都是变量", "DRC 由独立引擎显式检查", red)
    bullet(234, 87, "时钟树现场生成", "CTS 平衡，可用 useful skew", red)
    bullet(234, 60, "迭代按小时到天计", "签核前不敢随便重跑", red)
  })
]

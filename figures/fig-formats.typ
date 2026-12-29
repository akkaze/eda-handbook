#import "style.typ": *

// CeTZ 的 y 轴向上，下面所有坐标已按 548 - y 翻转
#fig(780, 548, {
  panel(30, 382, 720, 140, "design data")
  card(50, 402, 220, 84, "RTL", sub: ".v / .sv")
  card(280, 402, 220, 84, "Constraints", sub: ".sdc / .xdc")
  card(510, 402, 220, 84, "Netlist", sub: ".v / .blif / .json")

  panel(30, 234, 720, 118, "libraries and PDK")
  card(50, 250, 335, 66, "Timing and power", sub: ".lib (Liberty)")
  card(405, 250, 325, 66, "Physical abstract", sub: ".lef (tech + cells)")

  panel(30, 32, 720, 172, "physical and parasitics")
  card(50, 52, 220, 116, "Placed and routed", sub: ".def")
  card(280, 52, 220, 116, "Parasitics", sub: ".spef")
  card(510, 52, 220, 116, "Layout", sub: ".gds / .oas", tone: "accent")

  arrow((390, 382), (390, 352))
  tag(470, 364, "synthesis reads all three", muted, 7.5)
  arrow((390, 234), (390, 204))
  tag(470, 216, "place and route needs .lef + netlist", muted, 7.5)
  note(30, 14, "Every stage talks to the next one through a file format; that contract is what makes tools interchangeable.", 7.5)
})

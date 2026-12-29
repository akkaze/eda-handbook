#import "style.typ": *

// 坐标已翻转为 y 向上（330 - y）
#fig(880, 330, {
  codecard(30, 110, 320, 176, (
    "module and_or (",
    "  input  a, b, c, d, clk,",
    "  output reg q",
    ");",
    "  wire y = (a & b) | (~c & d);",
    "  always @(posedge clk)",
    "    q <= y;",
    "endmodule",
  ), size: 7.5)

  arrow((350, 198), (400, 198))
  card(400, 172, 110, 52, "Synthesis", sub: "Yosys", size: 9.5)

  panel(534, 96, 330, 208, "netlist — gate level")
  card(552, 222, 90, 42, "nand2_1", size: 8.5)
  card(662, 222, 90, 42, "nand2_1", size: 8.5)
  card(772, 222, 74, 42, "nand2_1", size: 8)
  card(552, 156, 90, 42, "inv_1", size: 8.5)
  card(662, 156, 90, 42, "dfxtp_1", size: 8.5)
  arrow((510, 198), (534, 198))

  arrow((700, 96), (700, 62))
  card(610, 16, 180, 46, "GDSII", sub: "after place and route", tone: "accent", size: 9.5)

  note(30, 68, "5 cells, 1 clock, 1 register.", 8.5, ink)
  note(30, 48, "The netlist that survives to tapeout.", 8.5)
})

#import "style.typ": *

#fig(840, 260, {
  card(30, 84, 170, 74, "OR(x, y)", sub: "¬(¬x · ¬y)", size: 11)
  arrow((200, 121), (262, 121))
  tag(231, 108, "AIG", muted, 7.5)

  card(262, 84, 176, 74, "AND node", sub: "two inverted edges", size: 10.5)
  arrow((438, 121), (500, 121))
  tag(469, 108, "techmap", muted, 7.5)

  card(500, 84, 150, 74, "nand2_1", sub: "one library cell", size: 10.5)
  arrow((650, 121), (706, 121))

  card(706, 84, 100, 74, "y", tone: "accent", size: 11)

  note(30, 196, "A library may have no OR cell, but OR is a NAND of the two inverted inputs.", 8.5)
  note(30, 216, "The inversions need no cell of their own: they merge into the gates driving them,", 8.5)
  note(30, 236, "so an OR costs one extra level rather than two more gates.", 8.5)
})

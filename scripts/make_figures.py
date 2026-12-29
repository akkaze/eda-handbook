#!/usr/bin/env python3
"""生成站点用的结构图（SVG）。

D2 的自动布局在这些"多节点 + 容器 + 回环"的图上会互相压字，
所以这里用显式坐标画图：每个图形是一个函数，坐标手写，风格统一。
输出到 figures/*.svg，再由 scripts/build.sh 复制到两个语言目录。

用法：python3 scripts/make_figures.py
"""

from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "figures"

INK = "#404040"
MUTED = "#6a737d"
TEAL = "#0f5b6b"
TEAL_LIGHT = "#2f7f8f"
BOX_FILL = "#f2f7f8"
BOX_FILL_ALT = "#e6f0f2"
PANEL_FILL = "#fafcfc"
RED = "#c0392b"
BLUE = "#2980b9"
FONT = "Lato, 'Noto Sans CJK SC', 'Source Han Sans SC', sans-serif"
MONO = "'DejaVu Sans Mono', Menlo, Consolas, monospace"


def esc(s: str) -> str:
    return (
        s.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
    )


def text(x, y, s, size=12, fill=INK, anchor="middle", bold=False, mono=False,
         italic=False, rotate=None):
    family = MONO if mono else FONT
    weight = "700" if bold else "400"
    style = ' font-style="italic"' if italic else ""
    tr = f' transform="rotate({rotate} {x} {y})"' if rotate is not None else ""
    return (
        f'<text x="{x}" y="{y}" font-family="{family}" font-size="{size}" '
        f'fill="{fill}" text-anchor="{anchor}" font-weight="{weight}"{style}{tr}>'
        f"{esc(s)}</text>"
    )


def box(x, y, w, h, title, sub=None, fill=BOX_FILL, stroke=TEAL,
        title_size=13.5, sub_size=11, rx=4, dashed=False, color=INK):
    dash = ' stroke-dasharray="5 4"' if dashed else ""
    out = [
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" '
        f'fill="{fill}" stroke="{stroke}" stroke-width="1.4"{dash}/>'
    ]
    cy = y + h / 2
    if sub:
        out.append(text(x + w / 2, cy - 3, title, title_size, color, bold=True))
        out.append(text(x + w / 2, cy + 15, sub, sub_size, MUTED))
    else:
        out.append(text(x + w / 2, cy + 5, title, title_size, color, bold=True))
    return "".join(out)


def panel(x, y, w, h, title):
    return (
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="{PANEL_FILL}" '
        f'stroke="#c9d6d9" stroke-width="1.2" stroke-dasharray="6 4"/>'
        + text(x + 14, y + 22, title, 12.5, TEAL_LIGHT, anchor="start", bold=True)
    )


def arrow(x1, y1, x2, y2, color=TEAL, dashed=False, width=1.6, marker="arrow"):
    dash = ' stroke-dasharray="6 4"' if dashed else ""
    return (
        f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" '
        f'stroke-width="{width}"{dash} marker-end="url(#{marker})"/>'
    )


def path(d, color=TEAL, dashed=False, width=1.6, marker="arrow"):
    dash = ' stroke-dasharray="6 4"' if dashed else ""
    return (
        f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}"{dash} '
        f'marker-end="url(#{marker})"/>'
    )


def line(x1, y1, x2, y2, color=TEAL, dashed=False, width=1.6):
    dash = ' stroke-dasharray="6 4"' if dashed else ""
    return (
        f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" '
        f'stroke-width="{width}"{dash}/>'
    )


def label(x, y, s, size=11, fill=MUTED, anchor="middle", bold=False, mono=False):
    return text(x, y, s, size, fill, anchor, bold, mono)


def code_block(x, y, w, h, lines, size=11.5):
    out = [
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="4" fill="#f8f8f8" '
        f'stroke="#d7dee0" stroke-width="1.2"/>'
    ]
    # 窗口小圆点
    for i, c in enumerate(["#e06c60", "#e6b34a", "#7fb069"]):
        out.append(f'<circle cx="{x + 14 + i * 12}" cy="{y + 13}" r="3.4" fill="{c}"/>')
    for i, src in enumerate(lines):
        out.append(
            text(x + 14, y + 40 + i * 19, src, size, INK, anchor="start", mono=True)
        )
    return "".join(out)


def svg(w, h, body):
    defs = (
        '<defs>'
        f'<marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
        f'markerHeight="7" orient="auto-start-reverse">'
        f'<path d="M0,0 L10,5 L0,10 z" fill="{TEAL}"/></marker>'
        f'<marker id="arrow-red" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
        f'markerHeight="7" orient="auto-start-reverse">'
        f'<path d="M0,0 L10,5 L0,10 z" fill="{RED}"/></marker>'
        "</defs>"
    )
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
        f'viewBox="0 0 {w} {h}" role="img">'
        f'<rect width="{w}" height="{h}" fill="#ffffff"/>'
        f"{defs}{body}</svg>\n"
    )


def write(name, w, h, body):
    (OUT / f"{name}.svg").write_text(svg(w, h, body), encoding="utf-8")
    print("wrote", name)


# ---------------------------------------------------------------- 流程图（蛇形）

def serpentine_flow(name, stages, note_cell=None):
    """3 列蛇形排布：第一行左→右，第二行右→左，第三行左→右。"""
    W, H = 920, 452
    bw, bh = 200, 56
    cols = [70, 360, 650]
    rows = [64, 196, 328]
    pos = [(cols[0], rows[0]), (cols[1], rows[0]), (cols[2], rows[0]),
           (cols[2], rows[1]), (cols[1], rows[1]), (cols[0], rows[1]),
           (cols[0], rows[2]), (cols[1], rows[2]), (cols[2], rows[2])]
    body = []
    for (x, y), (title, sub) in zip(pos, stages):
        body.append(box(x, y, bw, bh, title, sub))
    # 行内箭头
    body.append(arrow(cols[0] + bw, rows[0] + bh / 2, cols[1], rows[0] + bh / 2))
    body.append(arrow(cols[1] + bw, rows[0] + bh / 2, cols[2], rows[0] + bh / 2))
    # 行间竖向箭头
    body.append(arrow(cols[2] + bw / 2, rows[0] + bh, cols[2] + bw / 2, rows[1]))
    body.append(arrow(cols[2], rows[1] + bh / 2, cols[1] + bw, rows[1] + bh / 2))
    body.append(arrow(cols[1], rows[1] + bh / 2, cols[0] + bw, rows[1] + bh / 2))
    body.append(arrow(cols[0] + bw / 2, rows[1] + bh, cols[0] + bw / 2, rows[2]))
    body.append(arrow(cols[0] + bw, rows[2] + bh / 2, cols[1], rows[2] + bh / 2))
    body.append(arrow(cols[1] + bw, rows[2] + bh / 2, cols[2], rows[2] + bh / 2))
    # 返工回路
    y_start = rows[2] + bh / 2
    d = (f"M{cols[1] + bw / 2},{rows[2] + bh} L{cols[1] + bw / 2},{H - 16} "
         f"L36,{H - 16} L36,{rows[0] + bh / 2} L{cols[0]},{rows[0] + bh / 2}")
    body.append(path(d, RED, dashed=True, marker="arrow-red"))
    body.append(label(56, H - 46, "timing · congestion · remap", 10.5, RED, anchor="start"))
    body.append(label(56, H - 30, "rework", 11.5, RED, anchor="start", bold=True))
    write(name, W, H, "".join(body))


def fig_flow_asic():
    serpentine_flow("fig-flow-asic", [
        ("RTL", "Verilog / VHDL"),
        ("Simulation", "iverilog · Verilator"),
        ("Synthesis", "Yosys · techmap · abc"),
        ("Floorplan", "+ power grid"),
        ("Placement", "OpenROAD"),
        ("CTS + STA", "clock tree · timing"),
        ("Routing", "global → detailed"),
        ("Signoff", "DRC · LVS · STA"),
        ("GDSII", "tapeout"),
    ])


def fig_flow_fpga():
    W, H = 920, 452
    bw, bh = 200, 56
    cols = [70, 360, 650]
    rows = [64, 196, 328]
    stages = [
        ("RTL", "Verilog / SystemVerilog"),
        ("Synthesis", "Yosys synth_ice40"),
        ("Technology mapping", "LUT4 + FF + BRAM + DSP"),
        ("Packing", "LUT + FF → logic cell"),
        ("Placement", "nextpnr"),
        ("Routing", "nextpnr · router2"),
        ("Bitstream", ".asc / .bit"),
        ("Configure", "openFPGALoader"),
    ]
    body = []
    for (x, y), (t, s) in zip(
        [(cols[0], rows[0]), (cols[1], rows[0]), (cols[2], rows[0]),
         (cols[2], rows[1]), (cols[1], rows[1]), (cols[0], rows[1]),
         (cols[0], rows[2]), (cols[1], rows[2])], stages):
        body.append(box(x, y, bw, bh, t, s))
    body.append(arrow(cols[0] + bw, rows[0] + bh / 2, cols[1], rows[0] + bh / 2))
    body.append(arrow(cols[1] + bw, rows[0] + bh / 2, cols[2], rows[0] + bh / 2))
    body.append(arrow(cols[2] + bw / 2, rows[0] + bh, cols[2] + bw / 2, rows[1]))
    body.append(arrow(cols[2], rows[1] + bh / 2, cols[1] + bw, rows[1] + bh / 2))
    body.append(arrow(cols[1], rows[1] + bh / 2, cols[0] + bw, rows[1] + bh / 2))
    body.append(arrow(cols[0] + bw / 2, rows[1] + bh, cols[0] + bw / 2, rows[2]))
    body.append(arrow(cols[0] + bw, rows[2] + bh / 2, cols[1], rows[2] + bh / 2))
    # FPGA 上没有 GDS，第三个格子放说明
    body.append(
        f'<rect x="{cols[2]}" y="{rows[2]}" width="{bw}" height="{bh}" rx="4" '
        f'fill="none" stroke="#c9d6d9" stroke-dasharray="5 4" stroke-width="1.2"/>'
    )
    body.append(label(cols[2] + bw / 2, rows[2] + 22, "no mask, no GDS", 12, MUTED, bold=True))
    body.append(label(cols[2] + bw / 2, rows[2] + 40, "the bitstream is the layout", 11, MUTED))
    d = (f"M{cols[1] + bw / 2},{rows[2] + bh} L{cols[1] + bw / 2},{H - 16} "
         f"L36,{H - 16} L36,{rows[0] + bh / 2} L{cols[0]},{rows[0] + bh / 2}")
    body.append(path(d, RED, dashed=True, marker="arrow-red"))
    body.append(label(56, H - 30, "retry when timing fails", 11, RED, anchor="start"))
    write("fig-flow-fpga", W, H, "".join(body))


# ---------------------------------------------------------------- 文件格式

def fig_formats():
    W, H = 780, 560
    body = []
    body.append(panel(30, 30, 720, 140, "Design data"))
    body.append(box(50, 62, 220, 88, "RTL", " .v / .sv", BOX_FILL, TEAL))
    body.append(box(280, 62, 220, 88, "Constraints", ".sdc / .xdc", BOX_FILL, TEAL))
    body.append(box(510, 62, 220, 88, "Netlist", ".v / .blif / .json", BOX_FILL, TEAL))

    body.append(panel(30, 210, 720, 120, "Libraries and PDK"))
    body.append(box(50, 242, 335, 70, "Timing & power", ".lib (Liberty)", BOX_FILL, TEAL))
    body.append(box(405, 242, 325, 70, "Physical abstract", ".lef (tech + cells)", BOX_FILL, TEAL))

    body.append(panel(30, 370, 720, 160, "Physical and parasitics"))
    body.append(box(50, 402, 220, 108, "Placed & routed", ".def", BOX_FILL, TEAL))
    body.append(box(280, 402, 220, 108, "Parasitics", ".spef", BOX_FILL, TEAL))
    body.append(box(510, 402, 220, 108, "Layout", ".gds / .oas", BOX_FILL_ALT, TEAL))

    body.append(arrow(390, 170, 390, 210))
    body.append(label(400, 194, "synthesis reads all three", 10.5, MUTED, anchor="start"))
    body.append(arrow(390, 330, 390, 370))
    body.append(label(400, 354, "place & route needs .lef + netlist", 10.5, MUTED, anchor="start"))
    write("fig-formats", W, H, "".join(body))


# ---------------------------------------------------------------- 工具地图

def fig_tools():
    W, H = 900, 580
    body = []

    body.append(panel(30, 30, 840, 160, "Front end — verification and synthesis"))
    for i, (t, s) in enumerate([
        ("Icarus Verilog", "event simulation"),
        ("Verilator", "compiled sim · lint"),
        ("GTKWave", "waveforms"),
    ]):
        body.append(box(50 + i * 272, 62, 256, 48, t, s, title_size=12.5, sub_size=10.5))
    for i, (t, s) in enumerate([
        ("Yosys", "synthesis · techmap"),
        ("SymbiYosys", "formal (SMT)"),
        ("eqy", "logic equivalence"),
    ]):
        body.append(box(50 + i * 272, 124, 256, 48, t, s, title_size=12.5, sub_size=10.5))

    body.append(arrow(450, 190, 450, 220))
    body.append(label(460, 210, "gate-level netlist", 10.5, MUTED, anchor="start"))

    body.append(panel(30, 220, 840, 160, "Back end — physical design"))
    for i, (t, s) in enumerate([
        ("OpenROAD", "floorplan → route"),
        ("OpenSTA", "static timing"),
        ("KLayout", "DRC · LVS · GDS"),
    ]):
        body.append(box(50 + i * 272, 252, 256, 48, t, s, title_size=12.5, sub_size=10.5))
    for i, (t, s) in enumerate([
        ("Magic + Netgen", "layout · LVS"),
        ("ngspice", "SPICE simulation"),
        ("sky130 / gf180", "open PDKs"),
    ]):
        body.append(box(50 + i * 272, 314, 256, 48, t, s, title_size=12.5, sub_size=10.5))

    body.append(arrow(450, 380, 450, 410))
    body.append(label(460, 400, "same front end, different back end", 10.5, MUTED, anchor="start"))

    body.append(panel(30, 410, 840, 140, "FPGA path"))
    for i, (t, s) in enumerate([
        ("Yosys synth_ice40", "LUT mapping"),
        ("nextpnr", "place & route"),
        ("IceStorm / Trellis", "bitstream"),
    ]):
        body.append(box(50 + i * 272, 446, 256, 48, t, s, title_size=12.5, sub_size=10.5))
    body.append(label(50, 524, "iCE40 and ECP5 are fully documented at the bitstream level;",
                      10.5, MUTED, anchor="start"))
    body.append(label(50, 540, "larger vendors' devices still need vendor place-and-route.",
                      10.5, MUTED, anchor="start"))
    write("fig-tools", W, H, "".join(body))


# ---------------------------------------------------------------- RTL → 网表

def fig_rtl_to_netlist():
    W, H = 900, 360
    body = []
    body.append(code_block(30, 60, 320, 170, [
        "module and_or (",
        "  input  a, b, c, d, clk,",
        "  output reg q",
        ");",
        "  wire y = (a & b) | (~c & d);",
        "  always @(posedge clk)",
        "    q <= y;",
        "endmodule",
    ]))
    body.append(arrow(350, 145, 400, 145))
    body.append(box(400, 115, 110, 60, "Synthesis", "Yosys", title_size=12.5, sub_size=10.5))

    body.append(panel(540, 40, 330, 210, "Netlist — gate level"))
    cells = [
        (560, 80, "nand2_1"), (670, 80, "nand2_1"), (780, 80, "nand2_1"),
        (560, 150, "inv_1"), (670, 150, "dff_1"),
    ]
    for x, y, t in cells:
        body.append(box(x, y, 90, 44, t, None, title_size=11.5, rx=3))
    body.append(arrow(510, 145, 540, 145))

    body.append(arrow(705, 250, 705, 292))
    body.append(box(620, 292, 170, 48, "GDSII", "after place & route", BOX_FILL_ALT,
                    title_size=12.5, sub_size=10.5))
    body.append(label(30, 300, "5 cells, 1 clock, 1 register:", 11.5, MUTED, anchor="start"))
    body.append(label(30, 318, "the netlist that survives to tapeout", 11.5, MUTED, anchor="start"))
    write("fig-rtl-to-netlist", W, H, "".join(body))


# ---------------------------------------------------------------- AIG 映射

def fig_aig_mapping():
    W, H = 860, 300
    body = []
    body.append(box(40, 90, 180, 80, "OR(x, y)", "¬(¬x · ¬y)", title_size=14))
    body.append(arrow(220, 130, 285, 130))
    body.append(label(252, 118, "AIG", 10.5))
    body.append(box(285, 90, 180, 80, "AND node", "two inverted edges", title_size=13))
    body.append(arrow(465, 130, 530, 130))
    body.append(label(497, 118, "techmap", 10.5))
    body.append(box(530, 90, 160, 80, "nand2_1", "one library cell", title_size=13))
    body.append(arrow(690, 130, 745, 130))
    body.append(box(745, 90, 90, 80, "y", None, title_size=13, fill=BOX_FILL_ALT))

    body.append(label(40, 220, "A library may have no OR cell, but OR = NAND of the two inverted inputs.",
                      11.5, MUTED, anchor="start"))
    body.append(label(40, 240, "The inverted edges need no cell of their own: they merge into the gate",
                      11.5, MUTED, anchor="start"))
    body.append(label(40, 260, "driving them, so OR costs one extra level rather than two gates.",
                      11.5, MUTED, anchor="start"))
    write("fig-aig-mapping", W, H, "".join(body))


# ---------------------------------------------------------------- HPWL

def fig_hpwl():
    W, H = 860, 340
    body = []
    body.append(panel(30, 30, 420, 280, "One net, five pins"))
    # 引脚散布
    pins = [(90, 110), (250, 90), (390, 150), (130, 250), (330, 260)]
    xs = [p[0] for p in pins]
    ys = [p[1] for p in pins]
    x0, x1 = min(xs) - 26, max(xs) + 26
    y0, y1 = min(ys) - 26, max(ys) + 26
    body.append(
        f'<rect x="{x0}" y="{y0}" width="{x1 - x0}" height="{y1 - y0}" fill="#e6f0f2" '
        f'fill-opacity="0.45" stroke="{TEAL}" stroke-width="1.3" stroke-dasharray="6 4"/>'
    )
    for i, (px, py) in enumerate(pins):
        body.append(f'<rect x="{px - 22}" y="{py - 16}" width="44" height="32" rx="3" '
                    f'fill="{BOX_FILL}" stroke="{TEAL}" stroke-width="1.2"/>')
        body.append(label(px, py + 4, f"c{i + 1}", 10.5, INK))
    # 宽度与高度标注
    body.append(f'<line x1="{x0}" y1="{y1 + 18}" x2="{x1}" y2="{y1 + 18}" stroke="{RED}" '
                f'stroke-width="1.2" marker-start="url(#arrow-red)" marker-end="url(#arrow-red)"/>')
    body.append(label((x0 + x1) / 2, y1 + 34, "max x − min x", 10.5, RED))
    body.append(f'<line x1="{x0 - 18}" y1="{y0}" x2="{x0 - 18}" y2="{y1}" stroke="{RED}" '
                f'stroke-width="1.2" marker-start="url(#arrow-red)" marker-end="url(#arrow-red)"/>')
    body.append(text(x0 - 30, (y0 + y1) / 2, "max y − min y", 10.5, RED,
                     anchor="middle", rotate=-90))

    body.append(label(490, 90, "HPWL(net) =", 13, INK, anchor="start", bold=True))
    body.append(label(490, 116, "(max x − min x)", 13, TEAL, anchor="start", mono=True))
    body.append(label(490, 140, "+ (max y − min y)", 13, TEAL, anchor="start", mono=True))
    body.append(label(490, 180, "Total wirelength = Σ HPWL", 12.5, INK, anchor="start", mono=True))
    body.append(label(490, 226, "No routing needed, so placement can", 11.5, MUTED, anchor="start"))
    body.append(label(490, 244, "evaluate millions of moves quickly.", 11.5, MUTED, anchor="start"))
    body.append(label(490, 278, "It ignores congestion — which is why", 11.5, MUTED, anchor="start"))
    body.append(label(490, 296, "placement also penalizes density.", 11.5, MUTED, anchor="start"))
    write("fig-hpwl", W, H, "".join(body))


# ---------------------------------------------------------------- STA 路径

def fig_sta_path():
    W, H = 900, 330
    body = []
    body.append(box(40, 70, 120, 56, "Launch", "clock source", title_size=12))
    body.append(box(210, 70, 120, 56, "FF1", "CK → Q", title_size=12))
    body.append(box(380, 70, 140, 56, "Logic", "cells + wires", title_size=12))
    body.append(box(570, 70, 120, 56, "FF2", "D", title_size=12))
    body.append(box(740, 70, 120, 56, "Capture", "same clock edge", title_size=12))

    body.append(arrow(160, 98, 210, 98))
    body.append(arrow(330, 98, 380, 98))
    body.append(label(355, 88, "Tclk2q", 10.5))
    body.append(arrow(520, 98, 570, 98))
    body.append(label(545, 88, "Tlogic", 10.5))
    body.append(arrow(740, 98, 690, 98))
    body.append(label(718, 88, "Tskew", 10.5))

    body.append(f'<rect x="40" y="180" width="820" height="112" rx="5" fill="#f7fafb" '
                f'stroke="#dfe7e9" stroke-width="1"/>')
    body.append(label(60, 208, "arrival  = Tclk2q + Tlogic", 12.5, INK, anchor="start", mono=True))
    body.append(label(60, 234, "required = Tperiod + Tskew − Tsetup", 12.5, INK, anchor="start", mono=True))
    body.append(label(60, 266, "slack    = required − arrival      →  slack ≥ 0 means timing met",
                      12.5, TEAL, anchor="start", mono=True, bold=True))
    write("fig-sta-path", W, H, "".join(body))


# ---------------------------------------------------------------- 时钟树

def fig_clock_tree():
    W, H = 880, 340
    body = []
    body.append(box(40, 130, 130, 60, "Clock source", "PLL / pad", title_size=12))
    # buffer 树
    body.append(box(230, 130, 90, 50, "buf", None, title_size=12))
    body.append(box(370, 50, 90, 50, "buf", None, title_size=12))
    body.append(box(370, 210, 90, 50, "buf", None, title_size=12))
    leaves = [(560, 30), (560, 130), (560, 230)]
    for i, (lx, ly) in enumerate(leaves):
        body.append(box(lx, ly, 110, 46, f"FF leaf {i + 1}", None, title_size=11.5))

    body.append(line(170, 160, 230, 155))
    body.append(line(320, 155, 370, 75))
    body.append(line(320, 165, 370, 235))
    body.append(line(460, 75, 560, 53))
    body.append(line(460, 75, 560, 153))
    body.append(line(460, 235, 560, 253))
    for x, y in [(230, 155), (370, 75), (370, 235)]:
        body.append(f'<circle cx="{x}" cy="{y}" r="3" fill="{TEAL}"/>')

    body.append(label(40, 300, "skew = max leaf delay − min leaf delay", 12, INK, anchor="start", mono=True))
    body.append(label(40, 322, "latency = source → leaf delay; goal: small skew, bounded latency",
                      12, MUTED, anchor="start"))
    body.append(label(720, 320, "CTS", 12, TEAL, anchor="middle", bold=True))
    write("fig-clock-tree", W, H, "".join(body))


# ---------------------------------------------------------------- 布线

def fig_routing():
    W, H = 900, 300
    body = []
    body.append(box(30, 70, 170, 80, "Pins / pads", None, title_size=13))
    body.append(box(250, 70, 210, 80, "Global routing", "gcell graph, rough path", title_size=13, sub_size=10.5))
    body.append(box(510, 70, 210, 80, "Detailed routing", "exact tracks and vias", title_size=13, sub_size=10.5))
    body.append(box(770 - 40, 70, 150, 80, "DRC check", "KLayout deck", title_size=12.5, sub_size=10.5))
    body.append(arrow(200, 110, 250, 110))
    body.append(arrow(460, 110, 510, 110))
    body.append(label(485, 98, "guides", 10.5))
    body.append(arrow(720, 110, 730, 110))
    body.append(path("M845,150 L845,230 L615,230 L615,150", RED, dashed=True, marker="arrow-red"))
    body.append(label(730, 250, "rip-up and reroute", 11, RED))
    body.append(label(30, 250, "Global routing only decides roughly where a net goes; detailed routing",
                      11.5, MUTED, anchor="start"))
    body.append(label(30, 270, "commits to individual tracks and vias, then DRC decides if it was legal.",
                      11.5, MUTED, anchor="start"))
    write("fig-routing", W, H, "".join(body))


# ---------------------------------------------------------------- 签核

def fig_signoff():
    W, H = 900, 420
    body = []
    body.append(box(40, 40, 190, 60, "Routed layout", ".def / .gds", title_size=12.5, sub_size=10.5))
    body.append(arrow(230, 70, 280, 70))

    body.append(panel(280, 30, 430, 250, "Six independent checks"))
    checks = ["DRC", "LVS", "STA", "RCX", "IR drop", "Antenna"]
    subs = ["geometry", "connectivity", "timing", "parasitics", "power", "charge"]
    for i, (c, s) in enumerate(zip(checks, subs)):
        col, row = i % 3, i // 3
        body.append(box(300 + col * 136, 66 + row * 96, 124, 78, c, s,
                        title_size=12, sub_size=10))
    body.append(arrow(710, 70, 760, 70))
    body.append(box(760, 40, 110, 60, "Tapeout", "GDSII + reports", title_size=11.5, sub_size=10,
                    fill=BOX_FILL_ALT))
    body.append(path("M560,280 L560,340 L235,340 L235,100", RED, dashed=True, marker="arrow-red"))
    body.append(label(400, 362, "ECO · resize · reroute", 11, RED))
    body.append(label(40, 396, "Signoff re-checks the finished layout with signoff-grade models;",
                      11.5, MUTED, anchor="start"))
    body.append(label(40, 412, "in-flow estimates are not a substitute.", 11.5, MUTED, anchor="start"))
    write("fig-signoff", W, H, "".join(body))


if __name__ == "__main__":
    fig_flow_asic()
    fig_flow_fpga()
    fig_formats()
    fig_tools()
    fig_rtl_to_netlist()
    fig_aig_mapping()
    fig_hpwl()
    fig_sta_path()
    fig_clock_tree()
    fig_routing()
    fig_signoff()

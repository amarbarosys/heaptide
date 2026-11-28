# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# heaptide_gui FILE: a report's text in an imkit window (heaptide report DIR --gui). The wheel scrolls; closing the window exits.
from std.os import getenv
from std.os.path import exists
from std.sys import argv, exit, stderr
from max.gpu.host import DeviceContext
from imkit.draw import UW, UH, rgba
from imkit.font import Font
from imkit.layer import Layer
from imkit.theme import amarbaro
from imkit.ui import Ui
from imkit.window import Window

comptime FW = Float32(UW)
comptime FH = Float32(UH)
comptime LINE = Float32(16)  # one report line, px
comptime TOP = Float32(44)  # the first line, below the panel title


def font_path() -> String:
    var jb = "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Medium.ttf"
    return getenv("IMKIT_FONT", jb if exists(jb) else "/usr/share/fonts/TTF/Roboto-Medium.ttf")


def backdrop() -> List[UInt32]:
    """The amarbaro page: bg #080B10 with an olive dot grid (2 x 2 px every 24 px, offset 12)."""
    var bg = List[UInt32](length=UW * UH, fill=rgba(8, 11, 16, 255))
    for y in range(12, UH, 24):
        for x in range(12, UW, 24):
            for d in range(4):
                bg[(y + d // 2) * UW + x + d % 2] = rgba(35, 40, 28, 255)
    return bg^


def seg(mut u: Ui, x: Float32, y: Float32, s: Float32, a: Float32, b: Float32, c: Float32, d: Float32, w: Float32, col: UInt32):
    # brand symbol units (512 viewBox, translate(-88.83 -21.82) scale(1.347)), its bounding box moved to (x, y)
    u.line(x + (1.347 * a - 219.83) * s, y + (1.347 * b - 61.82) * s, x + (1.347 * c - 219.83) * s, y + (1.347 * d - 61.82) * s, w * 1.347 * s, col)


def mark(mut u: Ui, x: Float32, y: Float32, h: Float32):
    """The amarbaro symbol, h px tall, top left at (x, y): roots, crown, seed."""
    var s = h / 440.0
    var root = rgba(111, 151, 146, 255)
    var crown = rgba(42, 176, 160, 255)
    seg(u, x, y, s, 256, 250, 256, 290, 19, root)
    seg(u, x, y, s, 256, 290, 327.9, 325.1, 14, root)
    seg(u, x, y, s, 256, 290, 256, 370, 14, root)
    seg(u, x, y, s, 256, 290, 184.1, 325.1, 14, root)
    seg(u, x, y, s, 256, 250, 256, 172, 30, crown)
    seg(u, x, y, s, 256, 172, 166.8, 85.9, 25, crown)
    seg(u, x, y, s, 256, 172, 256, 48, 25, crown)
    seg(u, x, y, s, 256, 172, 345.2, 85.9, 25, crown)
    var cx = x + (1.347 * 256 - 219.83) * s
    var cy = y + (1.347 * 250 - 61.82) * s
    var r = 46 * 1.347 * s
    u.rect(cx - r, cy - r, cx + r, cy + r, r, rgba(159, 240, 224, 255))


def main() raises:
    var args = argv()
    if len(args) != 2:
        print("usage: heaptide_gui FILE", file=stderr)
        exit(2)
    var path = String(args[1])
    var lines = List[String]()
    for line in open(path, "r").read().split("\n"):
        lines.append(String(line))
    var heads = List[Bool]()  # an unindented line names a section
    for line in lines:
        heads.append(line.byte_length() > 0 and not line.startswith(" "))
    var u = Ui(Font(font_path(),[13, 16, 22]))
    u.set_theme(amarbaro())
    var ctx = DeviceContext()
    var layer = Layer(ctx, u)
    var win = Window("heaptide " + path, UW, UH, UW, UH, app_id="heaptide")
    var bg = backdrop()
    var title = String("heaptide report")
    var shown = Int((FH - TOP - 16.0) / LINE)  # lines that fit the panel
    var off = 0
    while True:
        var inp = win.poll()
        if inp.quit:
            break
        off = max(0, min(off - Int(inp.wheel * 3.0), max(0, len(lines) - shown)))
        u.begin(inp)
        u.panel(16, 16, FW - 16, FH - 16, "")
        mark(u, 32, 26, 20)
        _ = u.text(56, 28, title, 1, u.theme.text)
        u.clip(16, 16, FW - 24, FH - 16)  # long lines stop 8 px inside the border, not on it
        for i in range(min(shown, len(lines) - off)):
            var k = off + i
            _ = u.text(32, TOP + LINE * Float32(i), lines[k], 0, u.theme.accent if heads[k] else u.theme.text)
        u.unclip()
        u.finish()
        layer.render(u)
        win.present(Int(bg.unsafe_ptr()), Int(layer.pixels.unsafe_ptr()))

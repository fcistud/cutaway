"""Draw Cutaway's app icon: a room with its two near walls cut away, on tape yellow.

    python3 tools/make_icon.py
Writes the 1024 px App Store icon into the asset catalog, plus web icons and the social preview base.
"""
import math, os
import cairocffi as cairo

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TAPE, INK = (1.0, 0.78, 0.172), (0.137, 0.149, 0.169)


def hexc(h):
    h = h.lstrip("#"); return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def draw(ctx, size, bg=True):
    if bg:
        ctx.set_source_rgb(*TAPE); ctx.paint()
    c30, s30 = math.cos(math.radians(30)), math.sin(math.radians(30))
    t, h = 0.085, 0.56

    def raw(x, y, z): return ((x - y) * c30, (x + y) * s30 - z)
    pts = [raw(x, y, z) for x in (-t, 1) for y in (-t, 1.12) for z in (-0.06, h)]
    minx, maxx = min(p[0] for p in pts), max(p[0] for p in pts)
    miny, maxy = min(p[1] for p in pts), max(p[1] for p in pts)
    S = size * 0.70 / max(maxx - minx, maxy - miny)
    ox = size / 2 - (minx + maxx) / 2 * S
    oy = size / 2 - (miny + maxy) / 2 * S + size * 0.015

    def P(x, y, z): a, b = raw(x, y, z); return ox + a * S, oy + b * S

    def poly(points, fill, stroke=None, width=0.0):
        ctx.new_path(); ctx.move_to(*P(*points[0]))
        for p in points[1:]: ctx.line_to(*P(*p))
        ctx.close_path(); ctx.set_source_rgb(*fill)
        if stroke: ctx.fill_preserve(); ctx.set_source_rgb(*stroke); ctx.set_line_width(width); ctx.set_line_join(cairo.LINE_JOIN_ROUND); ctx.stroke()
        else: ctx.fill()

    lw = size * 0.012
    # floor slab edge, floor
    poly([(1, 0, -0.06), (1, 1, -0.06), (1, 1, 0), (1, 0, 0)], hexc("#C9D0CD"))
    poly([(0, 1, -0.06), (1, 1, -0.06), (1, 1, 0), (0, 1, 0)], hexc("#DDE2E0"))
    poly([(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)], hexc("#FAFBFA"))
    # the two walls that stay: inner faces, ends and the L-shaped top
    poly([(0, 0, 0), (0, 1, 0), (0, 1, h), (0, 0, h)], hexc("#2B2F35"))
    poly([(0, 0, 0), (1, 0, 0), (1, 0, h), (0, 0, h)], hexc("#3B4047"))
    poly([(1, -t, 0), (1, 0, 0), (1, 0, h), (1, -t, h)], hexc("#191B1F"))
    poly([(-t, 1, 0), (0, 1, 0), (0, 1, h), (-t, 1, h)], hexc("#191B1F"))
    poly([(-t, -t, h), (1, -t, h), (1, 0, h), (0, 0, h), (0, 1, h), (-t, 1, h)], hexc("#5A6068"))
    # a window in the right wall
    poly([(0.55, 0, 0.2), (0.85, 0, 0.2), (0.85, 0, 0.44), (0.55, 0, 0.44)], hexc("#BEDCEB"))
    # sofa against the left wall, in tape yellow
    x0, x1, y0, y1, z1 = 0.06, 0.30, 0.22, 0.74, 0.2
    poly([(x1, y0, 0), (x1, y1, 0), (x1, y1, z1), (x1, y0, z1)], hexc("#E5A800"), INK, lw * 0.8)
    poly([(x0, y1, 0), (x1, y1, 0), (x1, y1, z1), (x0, y1, z1)], hexc("#F2B600"), INK, lw * 0.8)
    poly([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], TAPE, INK, lw * 0.8)
    # a dimension line along the front edge, like a tape laid on the floor
    ctx.set_source_rgb(*INK); ctx.set_line_width(lw); ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    yd = 1.13
    ctx.move_to(*P(0, yd, 0)); ctx.line_to(*P(1, yd, 0)); ctx.stroke()
    for x in (0, 1):
        ctx.move_to(*P(x, yd - 0.05, 0)); ctx.line_to(*P(x, yd + 0.05, 0)); ctx.stroke()


def png(path, size, bg=True):
    s = cairo.ImageSurface(cairo.FORMAT_RGB24 if bg else cairo.FORMAT_ARGB32, size, size)
    ctx = cairo.Context(s); ctx.set_antialias(cairo.ANTIALIAS_BEST)
    draw(ctx, size, bg); os.makedirs(os.path.dirname(path), exist_ok=True); s.write_to_png(path)


if __name__ == "__main__":
    png(os.path.join(ROOT, "ios/Cutaway/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"), 1024)
    for n in (180, 192, 512):
        png(os.path.join(ROOT, f"docs/assets/icon-{n}.png"), n)
    png(os.path.join(ROOT, "docs/assets/mark.png"), 512, bg=False)
    print("icons written")

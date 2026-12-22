"""Draws Cutaway's app icon: a room with its near walls cut away, and a T. rex that doesn't fit in it, on tape yellow.

    python3 tools/make_icon.py      (needs cairocffi and pillow)
Writes the 1024 px App Store icon into the asset catalog, the iMessage sticker pack's icons and the website's.
icon_rex.png is the library's own T. rex (Quaternius, CC0), drawn with three.js.
"""
import io, json, math, os
import cairocffi as cairo
from PIL import Image, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TAPE, INK = (1.0, 0.78, 0.172), (0.137, 0.149, 0.169)
REX = Image.open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon_rex.png")).convert("RGBA")


def hexc(h):
    h = h.lstrip("#"); return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def room(size, dy=0.135):
    """The floor, the two walls that stay, and a tape along the front edge."""
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    ctx = cairo.Context(surface); ctx.set_antialias(cairo.ANTIALIAS_BEST); ctx.translate(0, dy * size)
    c30, s30 = math.cos(math.radians(30)), math.sin(math.radians(30))
    t, h = 0.085, 0.5

    def raw(x, y, z): return ((x - y) * c30, (x + y) * s30 - z)
    pts = [raw(x, y, z) for x in (-t, 1) for y in (-t, 1.12) for z in (-0.06, h)]
    minx, maxx = min(p[0] for p in pts), max(p[0] for p in pts)
    miny, maxy = min(p[1] for p in pts), max(p[1] for p in pts)
    S = size * 0.70 / max(maxx - minx, maxy - miny)
    ox = size / 2 - (minx + maxx) / 2 * S
    oy = size / 2 - (miny + maxy) / 2 * S + size * 0.015

    def P(x, y, z): a, b = raw(x, y, z); return ox + a * S, oy + b * S

    def poly(points, fill):
        ctx.new_path(); ctx.move_to(*P(*points[0]))
        for p in points[1:]: ctx.line_to(*P(*p))
        ctx.close_path(); ctx.set_source_rgb(*hexc(fill)); ctx.fill()

    poly([(1, 0, -0.06), (1, 1, -0.06), (1, 1, 0), (1, 0, 0)], "#C9D0CD")
    poly([(0, 1, -0.06), (1, 1, -0.06), (1, 1, 0), (0, 1, 0)], "#DDE2E0")
    poly([(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)], "#FAFBFA")
    poly([(0, 0, 0), (0, 1, 0), (0, 1, h), (0, 0, h)], "#2B2F35")
    poly([(0, 0, 0), (1, 0, 0), (1, 0, h), (0, 0, h)], "#3B4047")
    poly([(1, -t, 0), (1, 0, 0), (1, 0, h), (1, -t, h)], "#191B1F")
    poly([(-t, 1, 0), (0, 1, 0), (0, 1, h), (-t, 1, h)], "#191B1F")
    poly([(-t, -t, h), (1, -t, h), (1, 0, h), (0, 0, h), (0, 1, h), (-t, 1, h)], "#5A6068")
    ctx.set_source_rgb(*INK); ctx.set_line_width(size * 0.016); ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    y = 1.14
    ctx.move_to(*P(0, y, 0)); ctx.line_to(*P(1, y, 0)); ctx.stroke()
    for x in (0, 1):
        ctx.move_to(*P(x, y - 0.06, 0)); ctx.line_to(*P(x, y + 0.06, 0)); ctx.stroke()
    b = io.BytesIO(); surface.write_to_png(b)
    return Image.open(io.BytesIO(b.getvalue())).convert("RGBA")


def sticker(im, edge):
    """A white edge all round, as if cut out with scissors."""
    pad = edge * 2 + 8
    w = Image.new("RGBA", (im.width + 2 * pad, im.height + 2 * pad), (255, 255, 255, 0)); w.paste(im, (pad, pad), im)
    solid = w.getchannel("A").point(lambda v: 255 if v > 90 else 0)
    big = solid.filter(ImageFilter.GaussianBlur(edge * 0.62)).point(lambda v: 255 if v > 14 else 0).filter(ImageFilter.GaussianBlur(1.6))
    out = Image.new("RGBA", w.size, (255, 255, 255, 0)); out.putalpha(big)
    return Image.alpha_composite(out, w)


def draw(n=1024, bg=True):
    im = Image.new("RGBA", (n, n), tuple(round(c * 255) for c in TAPE) + (255 if bg else 0,))
    im.alpha_composite(room(n))
    k = 0.77 * n / REX.width
    s = sticker(REX.resize((round(REX.width * k), round(REX.height * k)), Image.LANCZOS), round(n * 0.0195))
    x, y = round(0.505 * n - s.width / 2), round(0.405 * n - s.height / 2)
    shade = Image.new("RGBA", s.size, (35, 38, 43, 0)); shade.putalpha(s.getchannel("A").filter(ImageFilter.GaussianBlur(n * 0.009)).point(lambda v: int(v * 0.38)))
    for layer, at in ((shade, (x + n // 256, y + n // 64)), (s, (x, y))):
        whole = Image.new("RGBA", (n, n), (0, 0, 0, 0)); whole.paste(layer, at, layer); im = Image.alpha_composite(im, whole)
    return im


def wide(icon, w, h):
    """The icon in the middle of a wider picture, as iMessage wants it."""
    out = Image.new("RGB", (w, h), tuple(round(c * 255) for c in TAPE))
    s = icon.resize((h, h), Image.LANCZOS); out.paste(s, ((w - h) // 2, 0)); return out


def main():
    icon = draw(2048).resize((1024, 1024), Image.LANCZOS).convert("RGB")
    icon.save(os.path.join(ROOT, "ios/Cutaway/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"))
    for n in (180, 192, 512): icon.resize((n, n), Image.LANCZOS).save(os.path.join(ROOT, f"docs/assets/icon-{n}.png"))
    draw(1024, bg=False).resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "docs/assets/mark.png"))
    folder = os.path.join(ROOT, "ios/CutawayStickers/Stickers.xcassets/iMessage App Icon.stickersiconset")
    os.makedirs(folder, exist_ok=True)
    images = []
    for idiom, w, h, scale, platform in [("iphone", 29, 29, 2, None), ("iphone", 29, 29, 3, None), ("iphone", 60, 45, 2, None), ("iphone", 60, 45, 3, None), ("ipad", 29, 29, 2, None),
                                         ("ipad", 67, 50, 2, None), ("ipad", 74, 55, 2, None), ("ios-marketing", 1024, 1024, 1, None), ("universal", 27, 20, 2, "ios"), ("universal", 27, 20, 3, "ios"),
                                         ("universal", 32, 24, 2, "ios"), ("universal", 32, 24, 3, "ios"), ("ios-marketing", 1024, 768, 1, "ios")]:
        name = f"icon-{idiom}-{w}x{h}@{scale}x.png"
        wide(icon, w * scale, h * scale).save(os.path.join(folder, name))
        images.append({"filename": name, "idiom": idiom, "scale": f"{scale}x", "size": f"{w}x{h}", **({"platform": platform} if platform else {})})
    json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(os.path.join(folder, "Contents.json"), "w"), indent=2)
    print("icons written")


if __name__ == "__main__": main()

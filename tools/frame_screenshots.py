"""Turn raw iPhone screenshots into App Store screenshots.

    pip install pillow
    python3 tools/frame_screenshots.py SCREENSHOTS_FOLDER OUT_FOLDER

SCREENSHOTS_FOLDER is what tools/screenshots.sh makes (GitHub's Macs save it to the "screenshots" branch on every
push). The camera's screens fill the whole picture, with the line taped over the wall; the other screens stand on
drawing paper in a phone, with the line taped above. The sets below (one per version of the app) pick screens by file
name, in App Store order. Writes 1206 x 2622 (iPhone with Dynamic Island, medium display: the size App Store Connect
requires) and 1320 x 2868 (large display).
"""
import os, sys
from PIL import Image, ImageDraw, ImageFont

TAPE, INK, PAPER, GRID = (255, 199, 44), (35, 38, 43), (250, 251, 250), (225, 230, 228)
HERE = os.path.dirname(os.path.abspath(__file__))
FONT = os.path.join(HERE, "..", "ios", "Cutaway", "Resources", "Fonts", "BarlowCondensed-Bold.ttf")
# Two versions of the app lead with different things (CUTAWAY_LEAD in ios/project.yml); each has its own set.
# (file, the line, one strip of tape for each part, and for the camera's screens how far down it goes, 0 to 1)
FILM = [
    ("camera.png", ["Put a T. rex", "in your room."], 0.155),
    ("camera-sharks.png", ["One tap, and", "it happens."], 0.155),
    ("camera-balloon.png", ["Your dog,", "as a giant balloon."], 0.555),
    ("camera-film.png", ["Film it.", "Share it."], 0.155),
]
FIT = [
    ("camera-fit.png", ["Will it fit? See it", "at its real size."], 0.155),
    ("comparebeds.png", ["Every size of bed,", "in the same spot."]),
]
APP_STORE_SETS = {
    "video": FILM + FIT + [
        ("things.png", ["More than 100 things,", "all of them free."]),
        ("room3d.png", ["Measure a room by", "walking around it."]),
    ],
    "room": FIT + [
        ("sizes.png", ["Every standard size,", "by country."]),
        ("plan.png", ["Will the door", "still open?"]),
        ("room3d.png", ["Measure a room by", "walking around it."]),
        ("numbers.png", ["See how exact", "every size is."]),
        FILM[0],
        ("things.png", ["More than 100 things,", "all of them free."]),
    ],
}
SIZES = [(1206, 2622), (1320, 2868)]


def tape(d, x, y, words, font, k):
    """A line of lettering on a strip of tape with torn ends, as in the app. Returns the strip's size."""
    l, _, r, _ = d.textbbox((0, 0), words, font=font, anchor="ls")
    cap = -d.textbbox((0, 0), "H", font=font, anchor="ls")[1]
    px, top, low, tooth, n = 38 * k, 34 * k, 40 * k, 13 * k, 16
    w, h = r - l + 2 * px, cap + top + low
    left = [(x + (tooth if i % 2 else 0), y + h * i / n) for i in range(n + 1)]
    right = [(x + w - (tooth if i % 2 else 0), y + h * i / n) for i in range(n, -1, -1)]
    d.polygon(left + right, fill=TAPE)
    d.text((x + px - l, y + top + cap), words, font=font, fill=INK, anchor="ls")
    return w, h


def strips(d, lines, y, W, k, most):
    """The line, one strip under another, the second pushed in a little. As big as fits, up to `most`."""
    size = most
    while True:
        font = ImageFont.truetype(FONT, int(size * k))
        if max(d.textlength(t, font=font) for t in lines) <= W - 190 * k or size < 90: break
        size -= 4
    for i, t in enumerate(lines):
        _, h = tape(d, -18 * k + (46 * k if i % 2 else 0), y, t, font, k)
        y += h - 5 * k
    return y


def whole(shot):
    """The Simulator draws the black pill at the top of the screen into its pictures, which a phone doesn't: over a film,
    it's filled in with the ceiling on either side of it."""
    img = shot.convert("RGB")
    W, H = img.size
    top = img.crop((0, 0, W, int(H * 0.1))).convert("L").point(lambda v: 255 if v == 0 else 0)
    box = top.getbbox()
    if not box or not (0.2 < (box[2] - box[0]) / W < 0.45): return img
    x0, y0, x1, y1 = box[0] - 6, box[1] - 6, box[2] + 6, box[3] + 6
    ends = Image.new("RGB", (2, y1 - y0))
    ends.paste(img.crop((x0 - 1, y0, x0, y1)), (0, 0))
    ends.paste(img.crop((x1, y0, x1 + 1, y1)), (1, 0))
    # from the middle of one end to the middle of the other, so that it starts and stops at their colours
    img.paste(ends.resize(((x1 - x0) * 2, y1 - y0), Image.BILINEAR).crop(((x1 - x0) // 2, 0, (x1 - x0) // 2 + x1 - x0, y1 - y0)), (x0, y0))
    return img


def film(shot, lines, down, size):
    """A camera screen is already a picture of the room: it fills the whole thing."""
    W, H = size
    s = max(W / shot.width, H / shot.height)
    big = whole(shot).resize((round(shot.width * s), round(shot.height * s)), Image.LANCZOS)
    img = big.crop(((big.width - W) // 2, 0, (big.width - W) // 2 + W, H))
    strips(ImageDraw.Draw(img), lines, H * down, W, W / 1206, 190)
    return img


def screen(shot, lines, size):
    """Any other screen: in a phone on drawing paper, as big as it goes, running off the bottom."""
    W, H = size
    k = W / 1206
    img = Image.new("RGB", (W, H), PAPER)
    d = ImageDraw.Draw(img)
    for i in range(0, int(max(W, H) / (90 * k)) + 1):
        d.line([(i * 90 * k, 0), (i * 90 * k, H)], fill=GRID, width=max(1, round(2 * k)))
        d.line([(0, i * 90 * k), (W, i * 90 * k)], fill=GRID, width=max(1, round(2 * k)))
    y = strips(d, lines, 92 * k, W, k, 168)
    top, sw = int(y + 64 * k), int(W - 132 * k)
    sh = int(shot.height * sw / shot.width)
    sx, r, b = (W - sw) // 2, int(118 * k), int(13 * k)
    mask = Image.new("L", (sw * 2, sh * 2), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw * 2 - 1, sh * 2 - 1], radius=r * 2, fill=255)
    d.rounded_rectangle([sx - b, top - b, sx + sw + b, top + sh + b], radius=r + b, fill=INK)
    img.paste(shot.convert("RGB").resize((sw, sh), Image.LANCZOS), (sx, top), mask.resize((sw, sh), Image.LANCZOS))
    return img


def main(src, out):
    for version, chosen in APP_STORE_SETS.items():
        folder = os.path.join(out, version)
        os.makedirs(folder, exist_ok=True)
        n = 0
        for name, lines, *down in chosen:
            path = os.path.join(src, name)
            if not os.path.exists(path):
                print("missing", name)
                continue
            n += 1
            shot = Image.open(path)
            for size in SIZES:
                img = film(shot, lines, down[0], size) if down else screen(shot, lines, size)
                dest = os.path.join(folder, f"{n:02d}-{os.path.splitext(name)[0]}-{size[0]}x{size[1]}.png")
                img.save(dest)                                # RGB, no transparency, as App Store Connect requires
                print("wrote", dest)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])

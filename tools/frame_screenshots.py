"""Turn raw iPhone screenshots into App Store screenshots: a tape-yellow caption band over the screen.

    pip install pillow
    python3 tools/frame_screenshots.py SCREENSHOTS_FOLDER OUT_FOLDER

Screenshots are used in file-name order (name them 1.png, 2.png ...). Captions come from captions.txt in the
same folder, one line per screenshot; without it, the default captions below are used.
Writes 1206 x 2622 (the size App Store Connect requires for iPhone) and 1320 x 2868 (large iPhones).
"""
import os, sys
from PIL import Image, ImageDraw, ImageFont

TAPE, INK, PAPER = (255, 199, 44), (35, 38, 43), (250, 251, 250)
HERE = os.path.dirname(os.path.abspath(__file__))
FONT = os.path.join(HERE, "..", "ios", "Cutaway", "Resources", "Fonts", "BarlowCondensed-Bold.ttf")
DEFAULT_CAPTIONS = [
    "Measure a room by walking around it",
    "A floor plan with every wall length",
    "See if the sofa fits before you buy",
    "Know how much paint to buy",
    "Send it in 3D. Opens on any phone",
    "No LiDAR? Tap the corners",
    "Moving? Check your furniture fits",
    "A two-page report for the landlord",
]
SIZES = [(1206, 2622), (1320, 2868)]


def wrap(draw, text, font, width):
    words, lines, line = text.split(), [], ""
    for w in words:
        test = (line + " " + w).strip()
        if draw.textlength(test, font=font) <= width or not line:
            line = test
        else:
            lines.append(line); line = w
    lines.append(line)
    return lines


def frame(shot, caption, size):
    W, H = size
    k = W / 1206
    canvas = Image.new("RGB", (W, H), PAPER)
    d = ImageDraw.Draw(canvas)
    band = int(560 * k)
    d.rectangle([0, 0, W, band], fill=TAPE)
    x, n = 0, 0
    while x < W:                                             # ruler ticks along the band, like a tape measure
        h = (46 if n % 10 == 0 else 30 if n % 5 == 0 else 16) * k
        d.rectangle([x, band - h, x + (5 if n % 10 == 0 else 3) * k, band], fill=INK)
        x += 15 * k; n += 1
    d.rectangle([0, band, W, band + 6 * k], fill=INK)
    font = ImageFont.truetype(FONT, int(118 * k))
    lines = wrap(d, caption, font, W - 140 * k)[:3]
    y = 70 * k + (3 - len(lines)) * 60 * k
    for line in lines:
        d.text((70 * k, y), line, font=font, fill=INK)
        y += 132 * k
    # the screen, scaled to fit under the band with a graphite border and rounded corners
    top = band + 70 * k
    avail_w, avail_h = W - 160 * k, H - top - 60 * k
    s = min(avail_w / shot.width, avail_h / shot.height)
    sw, sh = int(shot.width * s), int(shot.height * s)
    sx, sy = (W - sw) // 2, int(top)
    radius = int(64 * k)
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius=radius, fill=255)
    border = int(10 * k)
    d.rounded_rectangle([sx - border, sy - border, sx + sw + border, sy + sh + border], radius=radius + border, fill=INK)
    canvas.paste(shot.convert("RGB").resize((sw, sh), Image.LANCZOS), (sx, sy), mask)
    return canvas


def main(src, out):
    os.makedirs(out, exist_ok=True)
    shots = sorted(f for f in os.listdir(src) if f.lower().endswith((".png", ".jpg", ".jpeg")))
    cap_file = os.path.join(src, "captions.txt")
    captions = [l.strip() for l in open(cap_file, encoding="utf-8")] if os.path.exists(cap_file) else DEFAULT_CAPTIONS
    for i, name in enumerate(shots):
        caption = captions[i] if i < len(captions) else ""
        shot = Image.open(os.path.join(src, name))
        for size in SIZES:
            img = frame(shot, caption, size)
            path = os.path.join(out, f"{i + 1:02d}-{size[0]}x{size[1]}.png")
            img.save(path)                                    # RGB, no transparency, as App Store Connect requires
            print("wrote", path)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])

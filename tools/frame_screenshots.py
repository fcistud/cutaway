"""Turn raw iPhone screenshots into App Store screenshots: a tape-yellow caption band over the screen.

    pip install pillow
    python3 tools/frame_screenshots.py SCREENSHOTS_FOLDER OUT_FOLDER

SCREENSHOTS_FOLDER is what tools/screenshots.sh makes (GitHub's Macs save it to the "screenshots" branch on every
push). The sets below (one per version of the app) pick screens by file name, in App Store order, each with its caption. To change them, put a
captions.txt in the folder with lines like "plan.png: See if it fits before you buy".
Writes 1206 x 2622 (iPhone with Dynamic Island, medium display: the size App Store Connect requires) and
1320 x 2868 (large display).
"""
import os, sys
from PIL import Image, ImageDraw, ImageFont

TAPE, INK, PAPER = (255, 199, 44), (35, 38, 43), (250, 251, 250)
HERE = os.path.dirname(os.path.abspath(__file__))
FONT = os.path.join(HERE, "..", "ios", "Cutaway", "Resources", "Fonts", "BarlowCondensed-Bold.ttf")
# Two versions of the app lead with different things (CUTAWAY_LEAD in ios/project.yml); each has its own set.
APP_STORE_SETS = {
    "video": [
        ("home.png", "Film a room. Put anything in it"),
        ("shot.png", "A T. rex in your living room"),
        ("decorate.png", "Dogs, dinosaurs, sofas: 80 free models"),
        ("comparebeds.png", "Try every size of bed in your room"),
        ("sizes.png", "Every standard size, by country"),
        ("room3d.png", "Measure a room by walking around it"),
        ("numbers.png", "Know how exact every size is"),
        ("onboarding.png", "Free. No ads, no account"),
    ],
    "room": [
        ("comparebeds.png", "Try every size of bed in your room"),
        ("sizes.png", "Every standard size, by country"),
        ("plan.png", "See the space left on every side"),
        ("room3d.png", "Measure a room by walking around it"),
        ("decorate.png", "Furnish it in 3D before you buy"),
        ("shot.png", "Put anything in a video of your room"),
        ("numbers.png", "Know how exact every size is"),
        ("onboarding-room.png", "Free. No ads, no account"),
    ],
}
SIZES = [(1206, 2622), (1320, 2868)]


def wrap(draw, text, font, width):
    """Fewest lines that fit, then the break that makes them most even, so no word sits alone on a line."""
    words = text.split()
    greedy, line = [], ""
    for w in words:
        test = (line + " " + w).strip()
        if draw.textlength(test, font=font) <= width or not line:
            line = test
        else:
            greedy.append(line); line = w
    greedy.append(line)
    if len(greedy) != 2:
        return greedy
    best = greedy
    for i in range(1, len(words)):
        a, b = " ".join(words[:i]), " ".join(words[i:])
        wa, wb = draw.textlength(a, font=font), draw.textlength(b, font=font)
        if wa <= width and wb <= width and max(wa, wb) < max(draw.textlength(x, font=font) for x in best):
            best = [a, b]
    return best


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
    sets = APP_STORE_SETS
    cap_file = os.path.join(src, "captions.txt")
    if os.path.exists(cap_file):
        sets = {"custom": [tuple(part.strip() for part in line.split(":", 1)) for line in open(cap_file, encoding="utf-8") if ":" in line]}
    for version, chosen in sets.items():
        folder = os.path.join(out, version)
        os.makedirs(folder, exist_ok=True)
        n = 0
        for name, caption in chosen:
            path = os.path.join(src, name)
            if not os.path.exists(path):
                print("missing", name)
                continue
            n += 1
            shot = Image.open(path)
            for size in SIZES:
                img = frame(shot, caption, size)
                dest = os.path.join(folder, f"{n:02d}-{os.path.splitext(name)[0]}-{size[0]}x{size[1]}.png")
                img.save(dest)                                # RGB, no transparency, as App Store Connect requires
                print("wrote", dest)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])

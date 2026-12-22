"""Makes the website's films, their posters and the social preview picture from the videos the app makes of its own
scenes (the `clips` branch; push a commit with [clips] in its message to make them again) and of its example (the
`test-videos` branch, made by every full run).

    mkdir -p /tmp/films && git fetch origin clips test-videos
    git archive origin/clips | tar -x -C /tmp/films && git archive origin/test-videos | tar -x -C /tmp/films
    python3 tools/web_clip.py /tmp/films

Writes docs/assets/clips/<name>.mp4 (540 x 960, small enough to play on a landing page), <name>.jpg (its poster) and
docs/assets/og.png (1200 x 630, for links shared on social sites). Needs ffmpeg and Pillow.
"""
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "docs", "assets")
FONTS = os.path.join(ROOT, "ios", "Cutaway", "Resources", "Fonts")
TAPE, INK = (255, 199, 44), (35, 38, 43)
# each film: the video it comes from, the moment its poster shows, and where it starts and ends (seconds)
FILMS = {"trex": ("example-trex", 2.81, 1.0, 5.0), "dance": ("dance", 2.4, 0.5, 5), "sharks": ("sharks", 2.6, 0.4, 5), "puppies": ("puppies", 3.2, 0.6, 5),
         "snow": ("snow", 3.6, 0.6, 5), "crabs": ("crabs", 2.9, 0.6, 5), "balloon": ("balloon", 2.4, 0.9, 5)}


def run(*args):
    subprocess.run(args, check=True)


def still(src, at, dest, size="540:960", quality=5):
    run("ffmpeg", "-y", "-loglevel", "error", "-ss", str(at), "-i", src, "-frames:v", "1", "-vf", f"scale={size}:flags=lanczos", "-q:v", str(quality), dest)


def taped(d, xy, words, font, pad=(18, 6, 18, 14), teeth=7):
    """A line of lettering on a strip of tape with torn ends, as in the app. Returns the strip's height."""
    l, t, r, b = d.textbbox((0, 0), words, font=font, anchor="ls")
    asc = -d.textbbox((0, 0), "H", font=font, anchor="ls")[1]
    x, y = xy
    w, h = r - l + pad[0] + pad[2], asc + pad[1] + pad[3] + 8
    edge = [(x + (teeth if i % 2 else 0), y + h * i / 12) for i in range(13)]
    far = [(x + w - (teeth if i % 2 else 0), y + h * i / 12) for i in range(12, -1, -1)]
    d.polygon(edge + far, fill=TAPE)
    d.text((x + pad[0] - l, y + pad[1] + asc + 4), words, font=font, fill=INK, anchor="ls")
    return h


def social(src):
    """The T. rex across the whole card, with the line taped over the wall, as on the app's first screen."""
    W, H = 1200, 630
    with tempfile.TemporaryDirectory() as tmp:
        p = os.path.join(tmp, "still.png")
        still(src, FILMS["trex"][1], p, size="1080:1920")
        frame = Image.open(p).convert("RGB")
    k = W / frame.width
    shot = frame.resize((W, int(frame.height * k)), Image.LANCZOS)
    top = int(shot.height * 0.34)
    og = shot.crop((0, top, W, top + H))
    d = ImageDraw.Draw(og)
    bold = lambda s: ImageFont.truetype(os.path.join(FONTS, "BarlowCondensed-Bold.ttf"), s)
    y = 36
    y += taped(d, (-8, y), "Put a T. rex", bold(104)) - 4
    y += taped(d, (18, y), "in your room.", bold(104)) - 4
    taped(d, (-8, H - 92), "Cutaway, free on iPhone", bold(46), pad=(24, 8, 18, 14))
    og.save(os.path.join(ASSETS, "og.png"))


def main(folder):
    out = os.path.join(ASSETS, "clips")
    os.makedirs(out, exist_ok=True)
    for name, (source, at, start, end) in FILMS.items():
        src = os.path.join(folder, source + ".mp4")
        if not os.path.exists(src):
            print("missing", src)
            continue
        dest = os.path.join(out, name + ".mp4")
        run("ffmpeg", "-y", "-loglevel", "error", "-i", src, "-ss", str(start), "-to", str(end), "-an", "-vf", "scale=540:960:flags=lanczos", "-c:v", "libx264",
            "-preset", "slow", "-crf", "27", "-pix_fmt", "yuv420p", "-movflags", "+faststart", dest)
        still(src, at, os.path.join(out, name + ".jpg"))
        print(f"{name}  {os.path.getsize(dest) / 1024:.0f} KB, poster {os.path.getsize(dest[:-4] + '.jpg') / 1024:.0f} KB")
    if os.path.exists(os.path.join(folder, "example-trex.mp4")):
        social(os.path.join(folder, "example-trex.mp4"))


if __name__ == "__main__":
    main(sys.argv[1])

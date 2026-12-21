"""Makes the website's opening clip, its poster and the social preview image from the example video that the tests
export (the `videos/example-trex.mp4` file on the `screenshots` branch).

    python3 tools/web_clip.py path/to/example-trex.mp4

Writes docs/assets/example-trex.mp4 (540 x 960, small enough for a landing page), docs/assets/example-trex.jpg (the
poster, mid-roar) and docs/assets/og.png (1200 x 630, for links shared on social sites). Needs ffmpeg and Pillow.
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
POSTER_AT = 2.6          # seconds: the T. rex roaring, the camera on it


def run(*args):
    subprocess.run(args, check=True)


def main(src):
    clip = os.path.join(ASSETS, "example-trex.mp4")
    poster = os.path.join(ASSETS, "example-trex.jpg")
    # the clip without its end card (the page says where it's from), small and quick to start
    seconds = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", src],
                                   check=True, capture_output=True, text=True).stdout.strip())
    run("ffmpeg", "-y", "-loglevel", "error", "-i", src, "-t", f"{max(1.0, seconds - 1.0):.3f}", "-an",
        "-vf", "scale=540:960:flags=lanczos", "-c:v", "libx264", "-preset", "veryfast", "-crf", "26",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart", clip)
    run("ffmpeg", "-y", "-loglevel", "error", "-ss", str(POSTER_AT), "-i", src, "-frames:v", "1",
        "-vf", "scale=540:960:flags=lanczos", "-q:v", "4", poster)

    # the social image: the clip's frame on the left, the line on tape yellow on the right
    with tempfile.TemporaryDirectory() as tmp:
        still = os.path.join(tmp, "still.png")
        run("ffmpeg", "-y", "-loglevel", "error", "-ss", str(POSTER_AT), "-i", src, "-frames:v", "1", still)
        frame = Image.open(still).convert("RGB")
    W, H = 1200, 630
    og = Image.new("RGB", (W, H), TAPE)
    pic_w = 420
    k = pic_w / frame.width
    shot = frame.resize((pic_w, int(frame.height * k)), Image.LANCZOS)
    top = max(0, (shot.height - H) // 2 - 40)
    og.paste(shot.crop((0, top, pic_w, top + H)), (W - pic_w, 0))
    d = ImageDraw.Draw(og)
    d.line([(W - pic_w - 2, 0), (W - pic_w - 2, H)], fill=INK, width=4)
    # tape-measure ticks along the top of the yellow part
    for i, x in enumerate(range(0, W - pic_w, 12)):
        h = 30 if i % 10 == 0 else (20 if i % 5 == 0 else 11)
        d.rectangle([x, 0, x + 2, h], fill=INK)
    bold = ImageFont.truetype(os.path.join(FONTS, "BarlowCondensed-Bold.ttf"), 96)
    semi = ImageFont.truetype(os.path.join(FONTS, "BarlowCondensed-SemiBold.ttf"), 40)
    x = 56
    d.text((x, 112), "Put anything", font=bold, fill=INK)
    d.text((x, 206), "in your room.", font=bold, fill=INK)
    d.text((x, 340), "Film a room, add a T. rex or the sofa", font=semi, fill=INK)
    d.text((x, 388), "you're eyeing, and see what fits.", font=semi, fill=INK)
    d.text((x, 500), "Cutaway, free on iPhone", font=semi, fill=INK)
    og.save(os.path.join(ASSETS, "og.png"))
    for p in (clip, poster, os.path.join(ASSETS, "og.png")):
        print(f"{os.path.relpath(p, ROOT)}  {os.path.getsize(p) / 1024:.0f} KB")


if __name__ == "__main__":
    main(sys.argv[1])

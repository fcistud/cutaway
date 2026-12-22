"""Turns the website's stickers (tools/web_ar/make_stickers.py) into an iMessage sticker pack that comes with the app.

    python3 tools/stickers/make_pack.py      (needs pillow; run tools/make_icon.py for the pack's icon)
"""
import json, os, shutil, sys
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'web_ar'))
from words import SECTIONS

ITEMS = {i['id']: i for i in json.load(open(os.path.join(ROOT, 'docs', 'models', 'library.json')))['items']}
SET = os.path.join(ROOT, 'ios', 'CutawayStickers', 'Stickers.xcassets')
PACK = os.path.join(SET, 'Sticker Pack.stickerpack')
INFO = {'author': 'xcode', 'version': 1}
SIDE = 408                                  # iMessage's "regular" size


def write(path, data): json.dump(data, open(os.path.join(path, 'Contents.json'), 'w'), indent=2)


def main():
    shutil.rmtree(PACK, ignore_errors=True); os.makedirs(PACK)
    write(SET, {'info': INFO})
    # the ones people reach for first, then the rest in order
    first = ['trex', 'shiba', 'mech-panda', 'heart', 'great-white', 'star', 'skull', 'crab', 'blobfish', 'astro-panda', 'spider', 'bunny']
    ids = first + [i for _, _, l in SECTIONS for i in l if i not in first]
    total = 0
    for id in ids:
        folder = os.path.join(PACK, id + '.sticker'); os.makedirs(folder)
        im = Image.open(os.path.join(ROOT, 'docs', 'ar', 'img', id + '.png')).convert('RGBA')
        k = min((SIDE - 8) / im.width, (SIDE - 8) / im.height)
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        out = Image.new('RGBA', (SIDE, SIDE), (255, 255, 255, 0)); out.paste(im, ((SIDE - im.width) // 2, (SIDE - im.height) // 2), im)
        out.quantize(220, method=Image.Quantize.FASTOCTREE).save(os.path.join(folder, id + '.png'), optimize=True)
        total += os.path.getsize(os.path.join(folder, id + '.png'))
        write(folder, {'info': INFO, 'properties': {'accessibility-label': ITEMS[id]['name'], 'filename': id + '.png'}})
    write(PACK, {'info': INFO, 'properties': {'grid-size': 'regular'}, 'stickers': [{'filename': i + '.sticker'} for i in ids]})
    print(len(ids), 'stickers,', total // 1024, 'KB')


if __name__ == '__main__': main()

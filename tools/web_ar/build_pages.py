"""Builds the website's AR pages from the library: one page for each creature, the page that lists them, the sheet of
QR codes for classrooms, the pictures shown when a page is shared, and the sitemap.

    python3 tools/web_ar/build_pages.py      (needs segno and pillow; run make_ar.py, add_sounds.py and make_stickers.py first)
"""
import html, json, os, re, shutil, sys
import segno
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from words import SECTIONS, SLUGS, WORDS

REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
DOCS = os.path.join(REPO, 'docs')
AR = os.path.join(DOCS, 'ar')
SITE = 'https://fcistud.github.io/cutaway/'
ITEMS = {i['id']: i for i in json.load(open(os.path.join(DOCS, 'models', 'library.json')))['items']}
TIMES = json.load(open(os.path.join(AR, 'files', 'times.json')))
IDS = [i for _, _, l in SECTIONS for i in l]
FONTS = os.path.join(REPO, 'ios', 'Cutaway', 'Resources', 'Fonts')
e = html.escape


def slug(id): return SLUGS.get(id, id)


def both(s):
    """"{12 m}" as "12 m (39 ft)": the page doesn't know who's reading."""
    def one(m):
        words = m.group(1).split(' '); unit = words.pop()
        each, name = {'km': (0.6214, 'miles'), 'm': (3.2808, 'ft'), 'cm': (0.3937, 'in'), 'mm': (0.03937, 'in')}[unit]
        def far(w):
            try: x = float(w) * each
            except ValueError: return w
            r = round(x, -3) if x > 1000 else (round(x) if name != 'in' else (round(x, 1) if x < 1 else round(x * 2) / 2))
            return f'{int(r):,}' if r == int(r) else str(r)
        here = ' '.join(f'{int(w):,}' if w.isdigit() else w for w in words)
        return f"{here} {unit} ({' '.join(map(far, words))} {name})"
    return re.sub(r'\{([^}]*)\}', one, s)


def length(m):
    return f'{m * 100:.0f} cm' if m < 1 else (f'{m:.1f}'.rstrip('0').rstrip('.') + ' m')


def feet(m):
    inches = round(m / 0.0254); return f'{inches // 12}′ {inches % 12}″' if inches >= 12 and inches % 12 else (f'{inches // 12}′' if inches >= 12 else f'{inches}″')


def size(it): return it['size'][2] or it['size'][1]
def way(it): return 'tall' if it['size'][2] else 'long'
# how the ones that don't walk get about
MOVES = {'bee': 'flies', 'wasp': 'flies', 'spaceship': 'flies', 'planet-giant': 'floats', 'planet-blue': 'floats', 'heart': 'floats', 'star': 'floats',
         'snake': 'slithers', 'crab': 'scuttles', 'chest': 'hops', 'rover': 'drives'}


def moves(id):
    if ITEMS[id].get('floats') and ITEMS[id]['category'] == 'sea': return 'swims'
    return MOVES.get(id, 'walks')


def a(name): return ('an ' if name[0] in 'AEIOU' else 'a ') + (name if name in ('T. rex', 'Shiba Inu') or name[0:1].isdigit() else name[0].lower() + name[1:])


def qr(url, px=150):
    q = segno.make(url, error='m', micro=False)
    n = q.symbol_size(border=0)[0]
    d = []
    for y, row in enumerate(q.matrix):
        x = 0
        while x < n:
            if row[x]:
                w = 1
                while x + w < n and row[x + w]: w += 1
                d.append(f'M{x} {y}h{w}v1h-{w}z'); x += w
            else: x += 1
    return f'<svg class="qr" viewBox="-2 -2 {n + 4} {n + 4}" width="{px}" height="{px}" role="img" aria-label="QR code"><path fill="#fff" d="M-2 -2h{n + 4}v{n + 4}h-{n + 4}z"/><path fill="#23262B" d="{"".join(d)}"/></svg>'


def head(title, description, path, image, up, extra=''):
    url = SITE + path
    return f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{e(title)}</title>
<meta name="description" content="{e(description)}">
<meta property="og:type" content="website">
<meta property="og:title" content="{e(title)}">
<meta property="og:description" content="{e(description)}">
<meta property="og:image" content="{SITE}{image}">
<meta name="twitter:card" content="summary_large_image">
<meta name="theme-color" content="#FFC72C">
<link rel="canonical" href="{url}">
<link rel="icon" href="{up}assets/icon-192.png">
<link rel="apple-touch-icon" href="{up}assets/icon-180.png">
<link rel="stylesheet" href="{up}assets/site.css">
{extra}</head>
<body>
<header class="tape">
  <a class="mark" href="{up}index.html"><img src="{up}assets/icon-192.png" alt="">Cutaway</a>
  <nav aria-label="Site"><a href="{up}ar/index.html">All creatures</a><a href="{up}index.html">The app</a></nav>
</header>
'''


def foot(up):
    return f'''<footer class="site">
  <div class="wrap">
    <p><a href="{up}ar/index.html">All creatures</a> &nbsp; <a href="{up}ar/sheet.html">QR sheet for classrooms</a> &nbsp; <a href="{up}index.html">Cutaway for iPhone</a> &nbsp; <a href="{up}support.html">Help</a> &nbsp; <a href="{up}privacy.html">Privacy</a></p>
    <p>3D models by <a href="https://quaternius.com">Quaternius</a>, given to the public domain (CC0). Shown with Google's open-source <a href="https://modelviewer.dev">model-viewer</a>. This site isn't connected with Google or Apple. It has no ads, no accounts and no tracking.</p>
  </div>
</footer>
'''


def tile(id, up):
    it = ITEMS[id]
    return f'<li><a href="{up}{slug(id)}/index.html"><img src="{up}img/{id}.png" alt="" loading="lazy" width="{W[id][0]}" height="{W[id][1]}"><span>{e(it["name"])}</span></a></li>'


W = {i: Image.open(os.path.join(AR, 'img', i + '.png')).size for i in IDS}


def page(id):
    it = ITEMS[id]; name = it['name']; s = slug(id); line, more = WORDS[id]
    section = next(x for x in SECTIONS if id in x[2])
    real = id + '-real' if os.path.exists(os.path.join(AR, 'files', id + '-real.usdz')) else None
    sound = os.path.exists(os.path.join(AR, 'files', id + '.mp3'))
    t = TIMES[id]
    path = f'ar/{s}/'
    title = f'{name} in your room: free AR, no app needed'
    description = f'See {a(name)} in your own room through your phone\'s camera, moving{" and making a noise" if sound else ""}. Free on iPhone and Android, with nothing to install.'
    data = {'@context': 'https://schema.org', '@graph': [
        {'@type': '3DModel', 'name': name, 'description': line + ' ' + both(it.get('fact') or ''), 'isAccessibleForFree': True, 'license': 'https://creativecommons.org/publicdomain/zero/1.0/',
         'image': f'{SITE}ar/og/{id}.jpg', 'url': SITE + path, 'creator': {'@type': 'Person', 'name': 'Quaternius', 'url': 'https://quaternius.com'},
         'encoding': [{'@type': 'MediaObject', 'contentUrl': f'{SITE}ar/files/{id}.glb', 'encodingFormat': 'model/gltf-binary'},
                      {'@type': 'MediaObject', 'contentUrl': f'{SITE}ar/files/{id}.usdz', 'encodingFormat': 'model/vnd.usdz+zip'}]},
        {'@type': 'BreadcrumbList', 'itemListElement': [{'@type': 'ListItem', 'position': 1, 'name': 'All creatures', 'item': SITE + 'ar/'},
                                                        {'@type': 'ListItem', 'position': 2, 'name': name, 'item': SITE + path}]}]}
    here = {'id': id, 'name': name, 'files': '../files/', 'real': bool(real), 'sound': sound, 'speaks': t['speaks'], 'seconds': t['seconds'], 'page': SITE + path}
    cells = [('In your room', f'{length(size(it))} {way(it)}', feet(size(it)))]
    if it.get('real'): cells.append(('In real life', f'{length(it["real"])} {way(it)}', feet(it['real'])))
    cells.append(('It can', it['act'].lower() if it.get('act') else 'stand', ''))
    others = [i for i in section[2] if i != id][:5]
    if len(others) < 5: others += [i for i in ('trex', 'great-white', 'spider', 'mech-panda', 'skull') if i != id and i not in others][:5 - len(others)]
    facts = ''.join(f'<p>{e(both(x))}</p>' for x in (it.get('fact'), more) if x)
    big = f'<button class="btn quiet" id="real" type="button">Real size, {length(it["real"])} {way(it)}</button>' if real else ''
    hear = '<button class="hear" id="hear" type="button">Hear it</button>' if sound else ''
    return head(title, description, path, f'ar/og/{id}.jpg', '../../', f'<script type="application/ld+json">{json.dumps(data, ensure_ascii=False)}</script>\n') + f'''<main>
  <div class="wrap ar-page">
    <div class="ar-words">
      <h1>{e(name)}</h1>
      <p class="lead">{e(line)}</p>
    </div>
    <figure class="ar-stage">
      <div class="ar-view">
        <model-viewer id="view" src="../files/{id}.glb" poster="../img/{id}.png" alt="{e(name)} in 3D. Drag to turn it round." camera-controls disable-zoom disable-pan disable-tap
          touch-action="pan-y" autoplay camera-orbit="32deg 78deg auto" shadow-intensity="0.9" shadow-softness="0.7" exposure="1.1" tone-mapping="neutral" interaction-prompt="none" loading="eager"></model-viewer>
        {hear}
      </div>
      <dl class="titleblock" style="grid-template-columns: repeat({len(cells)}, minmax(0, 1fr))">{''.join(f'<div><dt>{e(k)}</dt><dd>{e(v)}{f" <small>{x}</small>" if x else ""}</dd></div>' for k, v, x in cells)}</dl>
    </figure>
    <div class="ar-go">
      <button class="btn" id="go" type="button"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2 3 7v10l9 5 9-5V7zM3 7l9 5 9-5M12 12v10" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/></svg>See it in your room</button>
      {big}
      <div class="ar-note" id="desk" hidden>
        {qr(SITE + path + '?from=qr', 132)}
        <p><strong>Open this page on your phone.</strong> Point its camera at this code, then tap See it in your room.</p>
      </div>
      <div class="ar-note" id="inapp" hidden>
        <p><strong>One more step.</strong> The app you're reading this in can't use the camera for this. Open the page in <span id="browser">Safari</span>.</p>
        <button class="mini" id="copy" type="button">Copy the link</button>
      </div>
      <p class="ar-tip" id="tip">Point your phone at the floor and move it a little. Pinch to change its size, and hold the shutter button to film it.</p>
      <button class="btn quiet" id="share" type="button" hidden>Send it to someone</button>
      <noscript><p><a rel="ar" href="../files/{id}.usdz"><img src="../img/{id}.png" alt="See {e(a(name))} in your room" width="160"></a></p></noscript>
    </div>
    {f'<section class="ar-facts"><h2>The real one</h2>{facts}</section>' if facts else ''}
  </div>

  <section class="band white">
    <div class="wrap">
      <h2>More to put in your room</h2>
      <ul class="stickers few">{''.join(tile(i, '../') for i in others)}</ul>
      <p><a href="../index.html">All {len(IDS)} creatures</a></p>
    </div>
  </section>

  <section class="band">
    <div class="wrap ar-app">
      <div>
        <h2>Make a video of it</h2>
        <p>In Cutaway, a free app for iPhone, {e(a(name))} {moves(id)} where you tap and follows you about, and people can walk in front of it. You get a finished video with its sounds in it, to share anywhere.</p>
        <p><a class="btn" data-get href="../../index.html">See the app</a></p>
      </div>
    </div>
  </section>
</main>
{foot('../../')}<script type="module" src="../../assets/vendor/model-viewer.min.js"></script>
<script type="module">
  import {{ start }} from "../../assets/ar.js";
  start({json.dumps(here, ensure_ascii=False)});
</script>
</body>
</html>
'''


def index():
    n = len(IDS)
    title = '3D animals and dinosaurs in your room: free AR, no app needed'
    description = f'Put a T. rex in your kitchen or a shark in your bedroom. {n} animated creatures that stand in your real room through your phone\'s camera, on iPhone and Android. Free, with nothing to install.'
    faq = [
        ('Which phones does it work on?', 'iPhones and iPads with iOS 13 or later, in Safari or Chrome, and most recent Android phones, in Chrome. On a computer you can turn the creatures round on the page, and there\'s a code to open each one on your phone.'),
        ('What happened to Google\'s 3D animals?', 'Google took most of its 3D animals out of Search in 2024, and its dinosaurs too. These are different models, made by an artist called Quaternius and given away for anyone to use. They work the same way: tap, point at the floor, and there it is. This site isn\'t connected with Google.'),
        ('Can I use this in a classroom?', 'Yes. There\'s a sheet of QR codes to print. Each code opens one creature on a phone or tablet, with a fact about it and its real size. There are no accounts and no ads, and nothing about the children is collected.'),
        ('Can I use the videos and pictures I take?', 'Yes, for anything. The models are in the public domain (CC0), so you don\'t have to ask or give credit.'),
        ('Is it really free?', 'Yes. There\'s nothing to buy here or in the app.'),
    ]
    data = {'@context': 'https://schema.org', '@graph': [
        {'@type': 'CollectionPage', 'name': title, 'description': description, 'url': SITE + 'ar/', 'isAccessibleForFree': True},
        {'@type': 'ItemList', 'numberOfItems': n, 'itemListElement': [{'@type': 'ListItem', 'position': k + 1, 'name': ITEMS[i]['name'], 'url': f'{SITE}ar/{slug(i)}/'} for k, i in enumerate(IDS)]}]}
    parts = ''.join(f'''
      <h2 id="{k}">{e(t)}</h2>
      <ul class="stickers">{''.join(tile(i, '') for i in l)}</ul>''' for k, t, l in SECTIONS)
    return head(title, description, 'ar/', 'ar/og/index.jpg', '../', f'<script type="application/ld+json">{json.dumps(data, ensure_ascii=False)}</script>\n') + f'''<main>
  <div class="wrap ar-index">
    <div class="ar-top">
      <div>
        <h1>Put a T. rex in your kitchen.</h1>
        <p class="lead">Pick a creature and see it standing on your own floor, moving and making a noise. It works in your phone's browser, on iPhone and Android, with nothing to install.</p>
      </div>
      <div class="ar-note" id="desk" hidden>
        {qr(SITE + 'ar/?from=qr', 132)}
        <p><strong>Open this page on your phone</strong> to see them in your room.</p>
      </div>
    </div>
    <nav class="ar-jump" aria-label="Kinds of creature">{''.join(f'<a href="#{k}">{e(t)}</a>' for k, t, _ in SECTIONS)}</nav>{parts}
  </div>
  <section class="band white">
    <div class="wrap two">
      <div>
        <h2>For teachers</h2>
        <p>Print a sheet of codes and put them round the room. Each one opens a creature on a phone or tablet, with its real size and something true about it.</p>
        <p><a class="btn" href="sheet.html">Print the QR sheet</a></p>
      </div>
      <div>
        <h2>Make a video of one</h2>
        <p>Cutaway for iPhone does more: creatures walk where you tap and follow you about, whole scenes play at once, and you can cut your own cat out of a photo and make it four metres tall. It's free, with no ads.</p>
        <p><a class="btn" data-get href="../index.html">See the app</a></p>
      </div>
    </div>
  </section>
  <section class="band">
    <div class="wrap">
      <h2>Questions</h2>
      {''.join(f"<details><summary>{e(q)}</summary><p>{e(t)}</p></details>" for q, t in faq)}
    </div>
  </section>
</main>
{foot('../')}<script type="module">
  import {{ phone, links }} from "../assets/ar.js";
  if (!phone) document.getElementById("desk").hidden = false;
  links();
</script>
</body>
</html>
'''


def sheet():
    title = 'QR sheet: 3D animals and dinosaurs for the classroom'
    description = 'A free sheet of QR codes to print. Each code puts a dinosaur or an animal in the room through a phone or tablet, with its real size and a fact. No accounts and no ads.'
    pick = [(k, t, [i for i in l if ITEMS[i].get('fact')][:12]) for k, t, l in SECTIONS[:4]]      # twelve to a page
    cards = ''.join(f'''
    <h2>{e(t)}</h2>
    <ul class="cards">{''.join(f"""
      <li><div class="pic"><img src="img/{i}.png" alt=""></div>{qr(SITE + 'ar/' + slug(i) + '/?from=sheet', 104)}
        <h3>{e(ITEMS[i]['name'])}</h3>{f"<p class='real'>{length(ITEMS[i]['real'])} {way(ITEMS[i])} in real life</p>" if ITEMS[i].get('real') else ''}
        <p>{e(both(ITEMS[i]['fact']))}</p></li>""" for i in l)}
    </ul>''' for _, t, l in pick)
    return head(title, description, 'ar/sheet.html', 'ar/og/index.jpg', '../') + f'''<main class="wrap ar-sheet">
  <div class="noprint">
    <h1>A sheet of creatures to print</h1>
    <p class="lead">Cut the cards out and put them round the room. Point a phone or tablet at a code, open the link and tap See it in your room. It works on iPhone, iPad and most Android phones and tablets, with nothing to install.</p>
    <p><button class="btn" type="button" onclick="print()">Print it</button></p>
  </div>{cards}
</main>
{foot('../')}</body>
</html>
'''


# ------------------------------------------------------------------ pictures for sharing
def font(px, bold=True): return ImageFont.truetype(os.path.join(FONTS, 'BarlowCondensed-Bold.ttf' if bold else 'BarlowCondensed-SemiBold.ttf'), px)


def paper():
    im = Image.new('RGB', (1200, 630), (250, 251, 250)); d = ImageDraw.Draw(im)
    for x in range(0, 1200, 42): d.line([(x, 0), (x, 630)], fill=(225, 230, 228))
    for y in range(0, 630, 42): d.line([(0, y), (1200, y)], fill=(225, 230, 228))
    d.rectangle([0, 548, 1200, 630], fill=(255, 199, 44)); d.line([(0, 547), (1200, 547)], fill=(35, 38, 43), width=4)
    for i, x in enumerate(range(0, 1200, 12)): d.line([(x, 549), (x, 549 + (34 if i % 10 == 0 else 24 if i % 5 == 0 else 14))], fill=(35, 38, 43), width=3 if i % 10 == 0 else 2)
    return im, d


def stick(im, id, box, turn=0):
    s = Image.open(os.path.join(AR, 'img', id + '.png')).convert('RGBA')
    k = min(box[2] / s.width, box[3] / s.height); s = s.resize((int(s.width * k), int(s.height * k)), Image.LANCZOS)
    if turn: s = s.rotate(turn, expand=True, resample=Image.BICUBIC)
    x, y = int(box[0] + (box[2] - s.width) / 2), int(box[1] + (box[3] - s.height) / 2)
    shade = Image.new('RGBA', s.size, (35, 38, 43, 0)); shade.putalpha(s.getchannel('A').point(lambda v: v // 5))
    im.paste(shade, (x + 4, y + 8), shade); im.paste(s, (x, y), s)


def tape(d, x, y, text, px):
    f = font(px); w = d.textlength(text, font=f); h = px * 1.18; n = 7
    edge = [(x, y)] + [(x + w + px * .7, y)]
    for i in range(n): edge += [(x + w + px * .7 - 5, y + h * (i + .5) / n), (x + w + px * .7, y + h * (i + 1) / n)]
    edge += [(x, y + h)]
    for i in reversed(range(n)): edge += [(x + 5, y + h * (i + .5) / n), (x, y + h * i / n)]
    d.polygon(edge, fill=(255, 199, 44)); d.text((x + px * .34, y + h * .47), text, font=f, fill=(35, 38, 43), anchor='lm')
    return h


def pictures():
    os.makedirs(os.path.join(AR, 'og'), exist_ok=True)
    for id in IDS:
        im, d = paper(); name = ITEMS[id]['name']
        stick(im, id, (560, 20, 600, 510))
        px = 104
        while d.textlength(name, font=font(px)) > 500 and px > 56: px -= 4
        h = tape(d, 48, 150, name, px)
        tape(d, 74, 150 + h - 6, 'in your room', 62)
        d.text((52, 420), 'Free, on iPhone and Android.', font=font(38, False), fill=(35, 38, 43)); d.text((52, 466), 'Nothing to install.', font=font(38, False), fill=(35, 38, 43))
        im.save(os.path.join(AR, 'og', id + '.jpg'), quality=84, optimize=True)
    im, d = paper()
    for id, box, turn in (('great-white', (640, 10, 330, 240), -4), ('skull', (980, 30, 190, 230), 5), ('mech-panda', (920, 250, 270, 290), 3), ('trex', (500, 170, 440, 370), 0)): stick(im, id, box, turn)
    h = tape(d, 48, 120, 'Put a T. rex', 100); tape(d, 78, 120 + h - 6, 'in your kitchen', 76)
    d.text((52, 400), f'{len(IDS)} creatures for your real room.', font=font(38, False), fill=(35, 38, 43)); d.text((52, 446), 'Free, with nothing to install.', font=font(38, False), fill=(35, 38, 43))
    im.save(os.path.join(AR, 'og', 'index.jpg'), quality=84, optimize=True)


def main():
    keep = {'files', 'img', 'og'}
    for d in os.listdir(AR):
        if d not in keep and os.path.isdir(os.path.join(AR, d)): shutil.rmtree(os.path.join(AR, d))
    for id in IDS:
        d = os.path.join(AR, slug(id)); os.makedirs(d)
        open(os.path.join(d, 'index.html'), 'w').write(page(id))
    open(os.path.join(AR, 'index.html'), 'w').write(index())
    open(os.path.join(AR, 'sheet.html'), 'w').write(sheet())
    if '--no-pictures' not in sys.argv: pictures()
    pages = ['', 'ar/'] + [f'ar/{slug(i)}/' for i in IDS] + ['ar/sheet.html', 'calculator.html', 'r/index.html', 'support.html', 'privacy.html']
    open(os.path.join(DOCS, 'sitemap.xml'), 'w').write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
                                                       + ''.join(f'  <url><loc>{SITE}{p}</loc></url>\n' for p in pages) + '</urlset>\n')
    print(len(IDS), 'creature pages,', sum(os.path.getsize(os.path.join(AR, 'og', f)) for f in os.listdir(os.path.join(AR, 'og'))) // 1024, 'KB of share pictures')


if __name__ == '__main__': main()

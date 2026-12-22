"""Draws every creature as a white-edged sticker for the website, with three.js in a headless browser.

    python3 tools/web_ar/make_stickers.py docs/ar/img trex cow …      (needs playwright and pillow)
"""
import base64, functools, http.server, io, json, os, socketserver, sys, threading
from PIL import Image, ImageChops, ImageFilter
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
DOCS = os.path.abspath(os.path.join(HERE, '..', '..', 'docs'))
PAGE = '''<!doctype html><script type=importmap>{"imports":{"three":"/assets/vendor/three.module.min.js","three/addons/":"/assets/vendor/addons/"}}</script>
<script type=module>
import * as THREE from 'three'; import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
const C=720, r=new THREE.WebGLRenderer({antialias:true,alpha:true,preserveDrawingBuffer:true}); r.setSize(C,C); r.setClearColor(0,0);
const L=new GLTFLoader();
window.draw=async(id,clip,T,dir)=>{ const f=await L.loadAsync('/models/'+id+'.glb'), s=new THREE.Scene();
 s.add(new THREE.HemisphereLight(0xffffff,0xb4b4b4,4.4)); const d=new THREE.DirectionalLight(0xffffff,3.0); d.position.set(-1.5,4,3); s.add(d); s.add(f.scene);
 const m=new THREE.AnimationMixer(f.scene), a=f.animations.find(x=>x.name===clip)||f.animations.find(x=>x.name==='stand')||f.animations[0]; if(a){m.clipAction(a).play(); m.setTime(T);}
 f.scene.updateMatrixWorld(true); const b=new THREE.Box3().setFromObject(f.scene,true), c=b.getCenter(new THREE.Vector3()), z=b.getSize(new THREE.Vector3()), R=Math.max(z.x,z.y,z.z)*.72;
 const cam=new THREE.OrthographicCamera(-R,R,R,-R,.001,R*40); cam.position.copy(c).add(new THREE.Vector3(...dir).normalize().multiplyScalar(R*10)); cam.lookAt(c);
 r.render(s,cam); return r.domElement.toDataURL('image/png'); };
document.title='ready';
</script>'''


class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=DOCS, **k)
    def do_GET(self):
        if self.path == '/draw.html':
            self.send_response(200); self.send_header('Content-Type', 'text/html'); self.end_headers(); self.wfile.write(PAGE.encode()); return
        super().do_GET()
    def log_message(self, *a): pass


class S(socketserver.ThreadingTCPServer): allow_reuse_address = True


def sticker(im, edge=13):
    """A white edge all round, and nothing beyond it."""
    a = im.getchannel('A'); im = im.crop(a.point(lambda v: 255 if v > 20 else 0).getbbox())
    pad = edge + 6
    w = Image.new('RGBA', (im.width + 2 * pad, im.height + 2 * pad), (255, 255, 255, 0)); w.paste(im, (pad, pad), im)
    solid = w.getchannel('A').point(lambda v: 255 if v > 90 else 0)
    big = solid.filter(ImageFilter.GaussianBlur(edge * 0.62)).point(lambda v: 255 if v > 14 else 0).filter(ImageFilter.GaussianBlur(1.1))
    out = Image.new('RGBA', w.size, (255, 255, 255, 0)); out.putalpha(big)
    return Image.alpha_composite(out, w)


def main():
    out, ids = sys.argv[1], sys.argv[2:]
    os.makedirs(out, exist_ok=True)
    items = {i['id']: i for i in json.load(open(os.path.join(DOCS, 'models', 'library.json')))['items']}
    srv = S(('127.0.0.1', 8794), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
    with sync_playwright() as p:
        b = p.chromium.launch(args=['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'])
        pg = b.new_page(); pg.goto('http://127.0.0.1:8794/draw.html'); pg.wait_for_function("document.title==='ready'")
        for id in ids:
            animal = items[id]['category'] == 'animals'
            data = pg.evaluate('([a,b,c,d])=>window.draw(a,b,c,d)', [id, 'walk' if animal else 'act', 0.35 if animal else 0.45, [0.62, 0.3, 1]])
            im = sticker(Image.open(io.BytesIO(base64.b64decode(data.split(',')[1]))).convert('RGBA'))
            im.thumbnail((520, 520), Image.LANCZOS)
            im.quantize(200, method=Image.Quantize.FASTOCTREE).save(os.path.join(out, id + '.png'), optimize=True)
        b.close()
    print(len(ids), 'stickers,', sum(os.path.getsize(os.path.join(out, i + '.png')) for i in ids) // 1024, 'KB')


if __name__ == '__main__': main()

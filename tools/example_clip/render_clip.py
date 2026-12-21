"""Films blender-anything's made-up night room as the app's 5-second example clip, with the true camera for every frame.

    BLENDER_ANYTHING=/path/to/blender-anything python3 render_clip.py OUT_DIR FIRST LAST
    SRC=OUT_DIR python3 make_shot.py ../../ios/Cutaway/Resources/Example     (packs the frames and cameras for the app)

Needs Blender as a Python module (pip install bpy). FIRST..LAST are frame numbers from 0 (all of it: 0 119).
The scene is copied from blender-anything's examples/make_example.py (MIT); the camera path (path.py) is Cutaway's:
someone standing by the bed pans across the room and finds the spot in front of the desk where the app's example
T. rex stands. PREVIEW=1 renders small, SAMPLES sets the samples, and REX=path/to/trex.glb stands the T. rex in the
room (for checking the framing only; the app adds its own).
"""
import json, math, os, sys
import bpy
BA = os.environ.get('BLENDER_ANYTHING', os.path.expanduser('~/blender-anything'))
KIT = os.path.join(BA, 'skills/blender-anything/scripts/blender')
sys.path.insert(0, KIT)
from kit import *

out, first, last = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
os.makedirs(out + '/frames', exist_ok=True)
W, H = 540, 960
F = 640.0 * H / 960            # the example's focal length, scaled from its 540 x 960 frames
FPS, SECONDS = 24, 5.0
if os.environ.get('PREVIEW'): W, H = 270, 480; F = 640.0 * H / 960
N = int(FPS * SECONDS)
S = reset(int(os.environ.get('SAMPLES', 16)), (W, H)); c = S.cycles; c.use_denoising = True; c.max_bounces = 5; c.diffuse_bounces = 3; c.glossy_bounces = 2; c.transmission_bounces = 2; c.transparent_max_bounces = 4

# --- the night room, exactly as make_example.py builds it --------------------------------
import random
rnd = random.Random(7)
def thing(name, c, size, m, rz=0): return box(name, c, size, m, rz, bevel=0)
def spots(surface, P, name):
    for i, (p, n) in enumerate(P): lump(f'spot {name} {i}', V(p), (.012,) * 3, mat('Spot', srgb(40, 36, 34)), amp=0)
C = [(0, 0), (-4.6, 0), (-4.6, -3.1), (0, -4.0)]; H_ = 2.75; names = ['north', 'west', 'south', 'east']; pitch, org = .45, (-.17, -.21)
quad('floor', [(*c, 0) for c in C], tiles('Tiles', pitch, org, 0, (176, 168, 150), (84, 74, 62), gap=.006)); quad('ceiling', [(*c, H_) for c in C][::-1], mat('Ceiling', srgb(226, 222, 212), .8))
for i, n in enumerate(names):
    a, b = V((*C[i], 0)), V((*C[(i + 1) % 4], 0)); quad(n, [a, b, b + V((0, 0, H_)), a + V((0, 0, H_))], mat('Paint ' + n, srgb(*[(196, 150, 96), (226, 216, 186), (226, 216, 186), (222, 214, 190)][i]), .65)); spots(n, [(a.lerp(b, rnd.uniform(.08, .92)) + V((0, 0, rnd.uniform(.4, 2.5))), 0) for _ in range(34)], n)
things = [('desk', (-3.3, -.36, .36), (1.4, .6, .72), mat('Walnut', srgb(112, 74, 48), .45), 0), ('bed', (-.95, -1.1, .24), (1.7, 1.5, .48), mat('Teal', srgb(24, 84, 88), .8), 0), ('crate', (-3.9, -2.2, .25), (.5, .5, .5), mat('Crate', srgb(150, 60, 48), .6), .4), ('cabinet', (-.5, -3.2, .55), (.6, .45, 1.1), mat('Dark cabinet', srgb(58, 44, 40), .55), -.2)]
for t in things: thing(*t)
tube('strip', [(-3.9, -.02, 1.9), (-3.4, -.02, 1.45), (-2.9, -.02, 1.35), (-2.4, -.02, 1.5), (-2.0, -.02, 1.95)], .005, strip_light('LED', (1, .95, .86, 1), 320, (0, -1, 0)))
haze = [{'sigma': .044, 'rgb': [.010, .013, .015]}, {'sigma': .14, 'rgb': [.030, .034, .036]}]
add_haze({'threshold': 6.0, 'clamp': 600.0, 'haze': haze})
# ------------------------------------------------------------------------------------------
cam = bpy.data.cameras.new('phone'); cam.sensor_fit = 'VERTICAL'; cam.sensor_height = 24; cam.lens = F / H * 24; cam.clip_start = .02
co = bpy.data.objects.new('phone', cam); S.collection.objects.link(co); S.camera = co
truth = json.load(open(os.path.join(BA, 'examples/night-room/truth.json')))
EV = sum(c['exposure'] for c in truth['cameras'].values()) / len(truth['cameras'])
S.view_settings.exposure = EV


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import path as P
from mathutils import Matrix as _M
def pose(t): return _M(P.pose(t))


REX = os.environ.get('REX')          # previews only: stand the T. rex where the app puts it, to check the framing
if REX:
    bpy.ops.import_scene.gltf(filepath=REX)
    roots = [o for o in bpy.context.selected_objects if o.parent is None]
    for o in roots: o.select_set(True)
    import mathutils
    lo = mathutils.Vector((1e9,) * 3); hi = -lo
    for o in bpy.context.selected_objects:
        if o.type == 'MESH':
            for c in o.bound_box:
                w = o.matrix_world @ mathutils.Vector(c); lo = mathutils.Vector(map(min, lo, w)); hi = mathutils.Vector(map(max, hi, w))
    k = P.REX_SIZE / (hi.z - lo.z)
    cam0 = P.pose(0); dx, dy = cam0[0][3] - P.REX_START[0], cam0[1][3] - P.REX_START[1]; l = math.hypot(dx, dy); dx, dy = dx / l, dy / l
    walk = float(os.environ.get('REX_WALKED', '0'))
    for o in roots:
        o.matrix_world = (mathutils.Matrix.Translation((P.REX_START[0] + dx * walk, P.REX_START[1] + dy * walk, 0))
                          @ mathutils.Matrix.Rotation(math.atan2(dy, dx) + math.pi / 2, 4, 'Z') @ mathutils.Matrix.Scale(k, 4)
                          @ mathutils.Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))) @ o.matrix_world


cams = {}
S.render.image_settings.file_format = 'JPEG'; S.render.image_settings.quality = 92
for f in range(first, last + 1):
    co.matrix_world = pose(f / (N - 1)); bpy.context.view_layer.update()
    cams[f] = [list(r) for r in co.matrix_world]
    S.render.filepath = f'{out}/frames/f_{f:04d}.jpg'
    if not os.path.exists(S.render.filepath): bpy.ops.render.render(write_still=True)
    print('FRAME', f, flush=True)
json.dump({'fps': FPS, 'size': [W, H], 'focal': F, 'exposure': EV, 'cameras': cams,
           'room': {'corners': C, 'height': H_}, 'things': [{'name': t[0], 'centre': t[1], 'size': t[2], 'rz': t[4]} for t in things]},
          open(f'{out}/cameras_{first:04d}_{last:04d}.json', 'w'))

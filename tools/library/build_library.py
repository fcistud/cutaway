"""Builds Cutaway's 3D library from free (CC0) model packs.

    pip install bpy; npm install --prefix tools/library
    python3 tools/library/build_library.py

Converts the .blend models to glTF, makes every model small (pack.mjs), works out how fast each creature walks and
when its feet land (gait.mjs), checks every animation the catalog names is in its file, and writes library.json for
the app (ios/Cutaway/Resources/Library) and the website (docs/models).
"""
import json, os, shutil, struct, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from catalog import PACKS, SOURCES, CATEGORIES, ITEMS

REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
APP = os.path.join(REPO, 'ios', 'Cutaway', 'Resources', 'Library')
WEB = os.path.join(REPO, 'docs', 'models')


def gltf_json(path):
    b = open(path, 'rb').read()
    assert b[:4] == b'glTF', path
    n = struct.unpack_from('<I', b, 12)[0]
    return json.loads(b[20:20 + n])


def convert_blend(src, dst):
    """Joins every mesh in a .blend into one object standing on the floor, and saves it as a .glb."""
    import bpy
    from mathutils import Matrix, Vector
    bpy.ops.wm.open_mainfile(filepath=src)
    for o in list(bpy.data.objects):
        if o.type != 'MESH': bpy.data.objects.remove(o, do_unlink=True)
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    assert meshes, src
    for o in meshes:
        o.hide_set(False); o.hide_viewport = False; o.hide_render = False
    vl = bpy.context.view_layer
    for o in vl.objects: o.select_set(False)
    meshes = [o for o in meshes if o.name in vl.objects]
    for o in meshes: o.select_set(True)
    vl.objects.active = meshes[0]
    with bpy.context.temp_override(active_object=meshes[0], selected_objects=meshes, selected_editable_objects=meshes):
        if len(meshes) > 1: bpy.ops.object.join()
    o = vl.objects.active
    if o.data.users > 1: o.data = o.data.copy()
    o.data.transform(o.matrix_world)                       # bake its placement into the mesh
    o.matrix_world = Matrix.Identity(4)
    for m in o.data.materials:                             # old files carry two outputs; keep one plain colour
        if m is None: continue
        colour = tuple(m.diffuse_color)
        if m.use_nodes and m.node_tree:
            p = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
            d = next((n for n in m.node_tree.nodes if n.type == 'BSDF_DIFFUSE'), None)
            if p: colour = tuple(p.inputs['Base Color'].default_value)
            elif d: colour = tuple(d.inputs['Color'].default_value)
        m.use_nodes = True
        N = m.node_tree.nodes
        N.clear()
        out = N.new('ShaderNodeOutputMaterial'); bsdf = N.new('ShaderNodeBsdfPrincipled')
        bsdf.inputs['Base Color'].default_value = colour; bsdf.inputs['Roughness'].default_value = 0.7
        m.node_tree.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    xs = [v.co.x for v in o.data.vertices]; ys = [v.co.y for v in o.data.vertices]; zs = [v.co.z for v in o.data.vertices]
    shift = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)))
    for v in o.data.vertices: v.co -= shift
    o.location = (0, 0, 0)
    bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', use_selection=True, export_apply=True,
                              export_animations=False, export_yup=True)


def measure(path, yaw_deg=0):
    """Width, depth and height of a model as it stands (glTF axes: x, z, y), after turning it by yaw."""
    import bpy, math
    from mathutils import Vector, Matrix
    bpy.ops.wm.read_homefile(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    bpy.context.view_layer.update()
    turn = Matrix.Rotation(math.radians(yaw_deg), 4, 'Z')
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in bpy.data.objects:
        if o.type != 'MESH': continue
        for c in o.bound_box:
            w = turn @ (o.matrix_world @ Vector(c)); lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
    d = hi - lo                                         # Blender: x width, y depth, z height
    return [round(d.x, 4), round(d.y, 4), round(d.z, 4)]


def main():
    for d in (APP, WEB):
        os.makedirs(d, exist_ok=True)
        for old in os.listdir(d):
            if old.endswith('.glb') or old == 'library.json': os.remove(os.path.join(d, old))
    tmp = tempfile.mkdtemp()
    jobs = []
    for it in ITEMS:
        src = os.path.join(SOURCES[it['pack']], it['source'])
        if not src.endswith('.glb'):
            glb = os.path.join(tmp, it['id'] + '.glb')
            convert_blend(src, glb)
            src = glb
        jobs.append({'in': src, 'out': os.path.join(APP, it['id'] + '.glb'), 'clips': it.get('anims', {}),
                     'without': it.get('without', []), 'trims': it.get('trims', {}), 'brighten': it.get('brighten', 0), 'png': it['pack'] == 'space'})
    listing = os.path.join(tmp, 'jobs.json')
    json.dump(jobs, open(listing, 'w'))
    log = subprocess.run(['node', os.path.join(HERE, 'pack.mjs'), listing], capture_output=True, text=True, check=True).stdout
    print('\n'.join(l for l in log.splitlines() if 'MISSING' in l or 'mended' in l))
    gaits = json.loads(subprocess.run(['node', os.path.join(HERE, 'gait.mjs')] + [j['out'] for j in jobs if j['clips']],
                                      capture_output=True, text=True, check=True).stdout.splitlines()[-1])
    out, total = [], 0
    for it in ITEMS:
        dst = os.path.join(APP, it['id'] + '.glb')
        have = {a.get('name') for a in gltf_json(dst).get('animations', [])}
        anims = {k: k for k in it.get('anims', {}) if k in have}
        shutil.copyfile(dst, os.path.join(WEB, it['id'] + '.glb'))
        size = os.path.getsize(dst); total += size
        entry = {k: it[k] for k in ('id', 'name', 'category', 'size', 'kind', 'fit', 'pack')}
        entry['file'] = it['id'] + '.glb'
        entry['shape'] = measure(dst, it.get('yaw', 0))
        for k in ('floats', 'hangs', 'yaw', 'act', 'speeds', 'real', 'voice', 'feet', 'trick', 'dances', 'fact', 'tags'):
            if k in it: entry[k] = it[k]
        if anims:
            entry['anims'] = anims
            g, tall = gaits[it['id']], entry['shape'][2]
            # metres a second at the default height, from the model's own stride; slow walkers are played faster by the app
            pace = {c: g[c]['pace'] / tall for c in ('walk', 'run') if c in g and g[c].get('pace', 0) / tall > 0.03}
            if pace and it['size'][2] > 0 and 'speeds' not in it:
                walk = pace.get('walk', pace.get('run', 1) / 3)
                entry['speeds'] = [round(walk * it['size'][2], 3), round(pace.get('run', walk * 2) * it['size'][2], 3)]
            steps = {c: [round(h / g[c]['T'], 3) for h in g[c]['hits']] for c in ('walk', 'run') if c in g and g[c].get('hits')}
            if steps and 'feet' in it: entry['steps'] = steps
        out.append(entry)
        print(f"{it['id']:20s} {size / 1024:7.0f} KB  {','.join(anims):40s} {entry.get('speeds', '')} {entry.get('steps', '')}")
    lib = {'version': 2, 'packs': PACKS, 'categories': [{'id': c, 'name': n} for c, n in CATEGORIES], 'items': out}
    for d in (APP, WEB):
        with open(os.path.join(d, 'library.json'), 'w') as fh: json.dump(lib, fh, indent=1, ensure_ascii=False)
    print(f'{len(out)} models, {total / 1048576:.1f} MB')


if __name__ == '__main__':
    main()

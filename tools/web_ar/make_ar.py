"""Turns library models into files a phone's own AR viewer can open from a web page, without the app:
a .usdz for iPhone (AR Quick Look) and a .glb for Android (Scene Viewer), each with one looping performance.

    python3 -I tools/web_ar/make_ar.py out_folder trex cow …      (needs bpy and usd-core)

The performance is the creature standing, doing its trick once, and standing again. It comes out room-sized, in metres.
Add -real to a name (trex-real) for a second pair of files at the size of the real animal.
Run add_sounds.py afterwards: it gives each its voice, in time with its performance.
"""
import json, math, os, sys
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
LIB = os.path.join(REPO, 'ios', 'Cutaway', 'Resources', 'Library')
ITEMS = {i['id']: i for i in json.load(open(os.path.join(LIB, 'library.json')))['items']}
FPS = 24


def bounds():
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in bpy.data.objects:
        if o.type != 'MESH': continue
        e = o.evaluated_get(dg); m = e.to_mesh()
        for v in m.vertices:
            w = o.matrix_world @ v.co; lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
        e.to_mesh_clear()
    return lo, hi


def make(wanted, out):
    id = wanted.removesuffix('-real')
    it = ITEMS[id]
    bpy.ops.wm.read_homefile(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = FPS
    bpy.ops.import_scene.gltf(filepath=os.path.join(LIB, it['file']))
    for o in list(bpy.data.objects):                       # the importer adds a shape to draw bones with
        if o.type == 'MESH' and o.name.startswith('Icosphere') and not o.vertex_groups and it['id'] != 'heart': bpy.data.objects.remove(o, do_unlink=True)
    arm = next((o for o in bpy.data.objects if o.type == 'ARMATURE'), None)
    actions = {a.name.split('_')[0].split('.')[0]: a for a in bpy.data.actions}
    frames, spoke = 1, None
    if arm:
        ad = arm.animation_data or arm.animation_data_create()
        ad.action = None
        for t in list(ad.nla_tracks): ad.nla_tracks.remove(t)
        plan = [('stand', 1.0)] + ([('act', 1.0)] if 'act' in actions else []) + ([('stand', 1.0)] if 'act' in actions else [])
        at = 1.0
        tracks = [ad.nla_tracks.new(), ad.nla_tracks.new()]
        for n, (name, _) in enumerate(plan):
            a = actions.get(name)
            if a is None: continue
            s = tracks[n % 2].strips.new(f'{name}{n}', int(round(at)), a)
            if hasattr(s, 'action_slot') and a.slots: s.action_slot = a.slots[0]
            s.extrapolation = 'NOTHING' if n else 'HOLD'
            if len(plan) == 1:                            # nothing but swimming: long enough to hear it once and wait
                s.repeat = max(1, math.ceil(6.5 * FPS / (s.frame_end - s.frame_start)))
                spoke = 1.0
            if name == 'act': spoke = (s.frame_start - 1) / FPS
            length = s.frame_end - s.frame_start
            blend = min(5, length / 3)
            if n: s.blend_in = blend
            at = s.frame_end - (blend if n < len(plan) - 1 else 0)
        frames = int(round(at))
    scene.frame_start, scene.frame_end = 1, max(1, frames)
    scene.frame_set(1)
    # real size, standing on the floor in the middle, facing out of the screen
    lo, hi = bounds(); size = hi - lo
    want = it['real'] if wanted != id else it['size'][2] if it['size'][2] > 0 else it['size'][1]
    k = want / (size.z if it['size'][2] > 0 else size.y)
    root = bpy.data.objects.new('Creature', None); scene.collection.objects.link(root)
    for o in bpy.data.objects:
        if o.parent is None and o is not root: o.parent = root
    root.scale = (k, k, k)
    root.location = Vector((-(lo.x + hi.x) / 2 * k, -(lo.y + hi.y) / 2 * k, -lo.z * k + min(it.get('floats', 0), 0.7)))
    for m in bpy.data.materials:
        if not m.use_nodes: continue
        p = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
        if p: p.inputs['Metallic'].default_value = 0; p.inputs['Roughness'].default_value = 0.75
    os.makedirs(out, exist_ok=True)
    usdz = os.path.join(out, wanted + '.usdz')
    bpy.ops.wm.usd_export(filepath=usdz, export_animation=frames > 1, export_armatures=True, export_materials=True, generate_preview_surface=True,
                          export_textures_mode='NEW', convert_orientation=True, export_global_forward_selection='NEGATIVE_Z', export_global_up_selection='Y',
                          root_prim_path='/Creature_root', export_lights=False, export_cameras=False, convert_world_material=False)
    glb = os.path.join(out, wanted + '.glb')
    bpy.ops.export_scene.gltf(filepath=glb, export_format='GLB', export_animations=frames > 1, export_animation_mode='SCENE', export_frame_range=True,
                              export_force_sampling=True, export_optimize_animation_size=True, export_yup=True, export_cameras=False, export_lights=False)
    times = os.path.join(out, 'times.json')
    known = json.load(open(times)) if os.path.exists(times) else {}
    known[wanted] = {'seconds': round(frames / FPS, 3), 'speaks': spoke if frames > 1 else None}
    json.dump(known, open(times, 'w'), indent=0, sort_keys=True)
    return frames / FPS, os.path.getsize(usdz), os.path.getsize(glb)


if __name__ == '__main__':
    out = os.path.abspath(sys.argv[1])
    for id in sys.argv[2:]:
        seconds, usdz, glb = make(id, out)
        print(f'\nAR {id:16s} {seconds:4.1f} s  usdz {usdz // 1024} KB  glb {glb // 1024} KB', flush=True)

"""Run the app's Blender room export in real Blender (bpy 5.3) and check what it builds.

    tools/bpyenv/bin/python tools/test_blender_room.py OUT_DIR [--render]
"""
import json, math, os, sys
import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cutaway_ref

out = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "/tmp/cutaway_blender")
os.makedirs(out, exist_ok=True)
room = cutaway_ref.sample_room()
room["name"] = "Example flat (Mariam's '''quote''' test)"          # names with quotes must not break the script
for w in room["walls"]:                                             # errors as Accuracy.filledIn writes them
    w["error"] = 0.025
for it in room["items"]:
    if not it["planned"]:
        it["error"] = 0.03
room["tapeCheck"] = {"what": "Wall 1", "app": 5.42, "tape": 5.40, "applied": True, "date": 0}
room["closure"] = 0.04
payload = {"app": "Cutaway", "version": 1, "units": "metric", "room": room}
text = json.dumps(payload, sort_keys=True).replace("'", "\\u0027")  # what the Swift exporter does
template = open(os.path.join(HERE, "..", "ios", "Cutaway", "Resources", "blender_room.py"), encoding="utf-8").read()
script = template.replace("__CUTAWAY_ROOM_JSON__", text)
path = os.path.join(out, "Example flat.py")
open(path, "w", encoding="utf-8").write(script)

before = set(bpy.data.scenes.keys())
exec(compile(script, path, "exec"), {"__name__": "__main__", "__file__": path})
new = [s for s in bpy.data.scenes if s.name not in before]
assert len(new) == 1, new
scene = new[0]
objs = {o.name: o for o in scene.objects}
print(sorted(objs))

# sizes are real: the sofa, wall 1 and the floor
sofa = objs["Sofa"]
assert abs(sofa.dimensions.x - 2.10) < 0.02 and abs(sofa.dimensions.y - 0.92) < 0.02, sofa.dimensions
assert abs(sofa.location.x - (0.50 - 2.7)) < 1e-6 and abs(sofa.location.y - -(2.40 - 2.3)) < 1e-6, sofa.location
fl = objs["Floor"]
assert abs(sum(p.area for p in fl.data.polygons) - 22.32) < 0.01
assert fl.data.polygons[0].normal.z > 0.99, "floor must face up"
w1 = objs["Wall 1"]
xs = [ (w1.matrix_world @ v.co).x for v in w1.data.vertices]
assert abs((max(xs) - min(xs)) - 5.6) < 0.01, (min(xs), max(xs))          # 5.4 m wall plus a 10 cm corner post at each end
ys = [ (w1.matrix_world @ v.co).y for v in w1.data.vertices]
assert max(ys) > 2.3 + 0.09 and min(ys) > 2.3 - 1e-6, "wall 1 must sit outside the room"
assert objs["Armchair"]["evidence"] == "estimated" and "planned" in objs["Armchair"]["basis"]
assert any(o.name.startswith("Window") for o in objs.values()) and any(o.name.startswith("Door") for o in objs.values())
ev = bpy.data.texts["Cutaway evidence"].as_string()
assert "| Sofa | measured | LiDAR scan, high confidence | 210 x 92 x 85 | 3.0 |" in ev, ev[:900]
assert "| Armchair | estimated | your planned size (not measured) | 85 x 85 x 90 |  |" in ev, ev[:900]
assert "Scale checked with a tape: Wall 1 540.0 cm, Cutaway had 542.0 cm (room corrected to match)" in ev, ev[:600]
assert "Drift found on returning to the first corner: 4.0 cm" in ev, ev[:600]
assert abs(objs["Wall 1"]["error_cm"] - 2.5) < 1e-9
print(ev.splitlines()[2])
for o in scene.objects:
    if o.type == "MESH":
        assert o.data.validate() is False, f"{o.name}: invalid mesh"

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "sample.blend"))
if "--render" in sys.argv:
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    scene.render.resolution_x, scene.render.resolution_y = 800, 600
    scene.render.filepath = os.path.join(out, "dollhouse.png")
    bpy.context.window_manager  # noqa
    bpy.ops.render.render(write_still=True, scene=scene.name)
    print("rendered", scene.render.filepath)
print("BLENDER ROOM EXPORT OK")

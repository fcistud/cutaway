"""Cutaway -> Blender, built with blender-anything's own kit (kit.py, MIT, github.com/TiElixir/blender-anything).

Rebuilds a room measured with the Cutaway iPhone app at real size: walls, doors, windows, and every piece of
furniture as a model from Cutaway's free library (CC0, by Quaternius). Every object says how it was measured, as
blender-anything does: measured, estimated or guessed, with its error in centimetres.

How to use it
  1. Keep this folder together: this script, kit.py and the models folder.
  2. Open Blender (4.2 or newer), go to the Scripting tab, open this file and click Run Script.
     Or from a terminal:  blender -P "this file.py"
It makes a new scene (nothing you have is touched), saves it as a .blend next to this file, and writes evidence.md:
the table of what was measured and what was guessed.
"""
import bpy, json, math, os, sys
from mathutils import Vector, Matrix


def here():
    t = getattr(bpy.context, "space_data", None)
    t = getattr(t, "text", None) if t else None
    for p in (getattr(t, "filepath", ""), globals().get("__file__", "")):
        if p and os.path.exists(bpy.path.abspath(p)):
            return os.path.dirname(os.path.abspath(bpy.path.abspath(p)))
    return os.getcwd()


HERE = here()
sys.path.insert(0, HERE)
from kit import reset, collection, mat, srgb, mesh, box, evidence, write_evidence, save, link   # blender-anything

PAYLOAD = json.loads(r'''__CUTAWAY_ROOM_JSON__''')
ROOM, MODELS, LIBRARY = PAYLOAD["room"], PAYLOAD.get("models", {}), PAYLOAD.get("library", {})
T = 0.10                                                        # wall thickness, as in the app
P = lambda p, z=0.0: (p["x"], -p["y"], z)                       # plan (x right, y down) to Blender (z up)
SOURCE = {"lidar": "LiDAR scan", "traced": "tapped corners", "shared": "shared link", "sample": "example"}.get(ROOM.get("source"), "Cutaway")

S = reset(64, (1920, 1080))
w = S.world.node_tree.nodes.get("Background")
if w: w.inputs[0].default_value = (0.95, 0.95, 0.95, 1); w.inputs[1].default_value = 1.0      # a bright, even room
S.view_settings.view_transform = "AgX" if "AgX" in [i.identifier for i in S.view_settings.bl_rna.properties["view_transform"].enum_items] else "Standard"

COL = {"wall": (238, 234, 226), "floor": (205, 178, 140), "door": (160, 118, 84), "glass": (190, 220, 235)}
WALL = mat("Wall", srgb(*COL["wall"]), 0.8)
FLOOR = mat("Floor", srgb(*COL["floor"]), 0.6)
DOOR = mat("Door", srgb(*COL["door"]), 0.5)
GLASS = mat("Glass", srgb(*COL["glass"]), 0.05, trans=1.0)
H = ROOM.get("height") or 2.5

# the floor
collection("Floor")
if len(ROOM["floor"]) >= 3:
    f = mesh("Floor", [P(p) for p in ROOM["floor"]], [tuple(range(len(ROOM["floor"])))], FLOOR)
    evidence(f, "measured" if ROOM.get("source") in ("lidar", "traced") else "estimated", f"outline from {SOURCE}",
             max(ROOM.get("floorErrors") or [0]) or None)

# walls, with gaps for doors and windows
collection("Walls")
def pieces(wall, openings):
    L = math.dist((wall["a"]["x"], wall["a"]["y"]), (wall["b"]["x"], wall["b"]["y"]))
    cuts = sorted(openings, key=lambda o: o["offset"])
    out, u = [], 0.0
    for o in cuts:
        u0, u1 = max(0, o["offset"] - o["width"] / 2), min(L, o["offset"] + o["width"] / 2)
        if u0 > u: out.append((u, u0, 0, wall["height"]))
        if o["bottom"] > 0.01: out.append((u0, u1, 0, o["bottom"]))
        top = o["bottom"] + o["height"]
        if top < wall["height"] - 0.01: out.append((u0, u1, top, wall["height"]))
        u = max(u, u1)
    if u < L: out.append((u, L, 0, wall["height"]))
    return out, L

centre = Vector((sum(p["x"] for p in ROOM["floor"] or [{"x": 0}]) / max(1, len(ROOM["floor"])),
                 -sum(p["y"] for p in ROOM["floor"] or [{"y": 0}]) / max(1, len(ROOM["floor"])), 0))
for i, wall in enumerate(ROOM["walls"]):
    a, b = Vector(P(wall["a"])), Vector(P(wall["b"]))
    d = (b - a).normalized()
    n = Vector((d.y, -d.x, 0))
    if n.dot(centre - a) > 0: n = -n                            # outward, so the wall stands outside the floor
    rz = math.atan2(d.y, d.x)
    mine = [o for o in ROOM["openings"] if o["wall"] == i]
    parts, L = pieces(wall, mine)
    for k, (u0, u1, z0, z1) in enumerate(parts):
        c = a + d * ((u0 + u1) / 2) + n * (T / 2) + Vector((0, 0, (z0 + z1) / 2))
        o = box(f"Wall {i + 1}" + (f" part {k + 1}" if len(parts) > 1 else ""), c, (u1 - u0, T, z1 - z0), WALL, rz=rz, bevel=0)
        evidence(o, wall.get("evidence", "estimated"), f"wall {i + 1} from {SOURCE}", wall.get("error"))
    for j, op in enumerate(mine):
        c = a + d * op["offset"] + n * (T / 2) + Vector((0, 0, op["bottom"] + op["height"] / 2))
        if op["kind"] == "door":
            o = box(f"Door {i + 1}.{j + 1}", c, (op["width"] - 0.02, 0.04, op["height"] - 0.01), DOOR, rz=rz, bevel=0)
        elif op["kind"] == "window":
            o = box(f"Window {i + 1}.{j + 1}", c, (op["width"], 0.012, op["height"]), GLASS, rz=rz, bevel=0)
        else:
            continue
        evidence(o, op.get("evidence", "estimated"), f"{op['kind']} in wall {i + 1}", op.get("error"))

# furniture: Cutaway's library models, sized as the app sizes them
collection("Furniture")
COLOURS = {"storage": (196, 172, 140), "bed": (150, 170, 200), "sofa": (120, 140, 160), "table": (176, 132, 92),
           "chair": (170, 120, 90), "tv": (40, 40, 44), "rug": (176, 120, 96), "planned": (255, 199, 44)}

def ray(p, d, poly):
    best = None
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        e = (b["x"] - a["x"], b["y"] - a["y"])
        den = d[0] * e[1] - d[1] * e[0]
        if abs(den) < 1e-12: continue
        ap = (a["x"] - p[0], a["y"] - p[1])
        t = (ap[0] * e[1] - ap[1] * e[0]) / den
        u = (ap[0] * d[1] - ap[1] * d[0]) / den
        if t > 1e-9 and -1e-9 <= u <= 1 + 1e-9: best = t if best is None else min(best, t)
    return best

def place_model(it, model_id):
    """Imports a library model and sizes it like RoomScene.itemNode in the app. Returns its objects, or None."""
    lib = LIBRARY.get(model_id)
    path = os.path.join(HERE, "models", model_id + ".glb")
    if not lib or not os.path.exists(path): return None
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:                                               # into this collection only
        for c in list(o.users_collection): c.objects.unlink(o)
        link(o)
    content = bpy.data.objects.new(f"{it['label']} (model)", None); link(content)
    for o in new:
        if o.parent is None: o.parent = content
    content.rotation_euler = (0, 0, math.radians(lib.get("yaw", 0)))
    bpy.context.view_layer.update()
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in new:
        if o.type != "MESH": continue
        for c in o.bound_box:
            v = o.matrix_world @ Vector(c); lo = Vector(map(min, lo, v)); hi = Vector(map(max, hi, v))
    size = hi - lo
    if min(size) < 1e-6: return None
    wd, dp, turn = it["width"], it["depth"], 0.0
    lw, ld = lib["size"][0], lib["size"][1]
    if lib["fit"] == "stretch" and lw > 0 and ld > 0 and (lw > ld) != (wd > dp) and abs(wd - dp) > 0.05:
        wd, dp, turn = dp, wd, math.pi / 2
    if not it["planned"] and len(ROOM["floor"]) >= 3:
        ang = it["angle"]
        f = (math.cos(ang), math.sin(ang)) if turn else (-math.sin(ang), math.cos(ang))
        ahead, behind = ray((it["x"], it["y"]), f, ROOM["floor"]), ray((it["x"], it["y"]), (-f[0], -f[1]), ROOM["floor"])
        if ahead is not None and behind is not None and ahead + 0.05 < behind: turn += math.pi
    if lib["fit"] == "stretch": s = (wd / size.x, dp / size.y, it["height"] / size.z)
    else:
        k = it["height"] / size.z if it["height"] > 0 else dp / size.y
        s = (k, k, k)
    pivot = bpy.data.objects.new(it["label"], None); link(pivot)
    content.parent = pivot
    content.matrix_parent_inverse = Matrix.Identity(4)
    content.location = (-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z)
    pivot.scale = s
    holder = bpy.data.objects.new(f"{it['label']} at its spot", None); link(holder)
    pivot.parent = holder
    pivot.rotation_euler = (0, 0, turn)
    holder.location = P(it, it["bottom"])
    holder.rotation_euler = (0, 0, -it["angle"])
    basis = "you added it to try" if it["planned"] else f"furniture from {SOURCE}"
    for o in new:
        if o.type == "MESH": evidence(o, it.get("evidence", "estimated"), f"{it['label']}: {basis}", it.get("error"))
    return new

for k, it in enumerate(ROOM["items"]):
    model_id = MODELS.get(it["id"])
    if model_id and place_model(it, model_id): continue
    colour = COLOURS["planned"] if it["planned"] else COLOURS.get(it["kind"], (180, 180, 186))
    o = box(it["label"], Vector(P(it, it["bottom"] + it["height"] / 2)), (it["width"], it["depth"], it["height"]),
            mat(f"Furniture {it['kind']}", srgb(*colour), 0.7), rz=-it["angle"])
    evidence(o, it.get("evidence", "estimated"), f"{it['label']}: " + ("you added it to try" if it["planned"] else f"furniture from {SOURCE}"), it.get("error"))

# a camera for the dollhouse view, 56 degrees above the floor, and soft light
collection("Camera and light")
xs = [p["x"] for p in ROOM["floor"]] or [0]; ys = [-p["y"] for p in ROOM["floor"]] or [0]
look = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, H * 0.3))
r = max(1.5, max(max(xs) - min(xs), max(ys) - min(ys)) * 0.75)
cam = bpy.data.cameras.new("Camera"); cam.lens = 35
co = link(bpy.data.objects.new("Camera", cam))
el, az = math.radians(56), math.radians(-135)
co.location = look + Vector((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el))) * r * 3.2
co.rotation_euler = (look - co.location).to_track_quat("-Z", "Y").to_euler()
S.camera = co
sun = bpy.data.lights.new("Sun", "SUN"); sun.energy = 3.0; sun.angle = math.radians(8)
so = link(bpy.data.objects.new("Sun", sun)); so.rotation_euler = (math.radians(40), math.radians(15), math.radians(-35))
evidence(so, "guessed", "a light to see the model by; the room's own light wasn't measured")

name = ROOM.get("name") or "Room"
write_evidence(os.path.join(HERE, "evidence.md"))
txt = bpy.data.texts.new("Cutaway evidence"); txt.from_string(open(os.path.join(HERE, "evidence.md"), encoding="utf-8").read())
save(os.path.join(HERE, f"{name}.blend"))
print("Cutaway: rebuilt", name, "with", len(ROOM["items"]), "pieces of furniture, using blender-anything's kit")

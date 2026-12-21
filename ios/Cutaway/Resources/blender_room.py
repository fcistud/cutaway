"""Cutaway -> Blender: rebuilds a room scanned with the Cutaway iPhone app, at real size.

How to use it
  1. Open Blender (4.2 or newer).
  2. Go to the Scripting tab, click Open, choose this file, then click Run Script.
     From a terminal you can also run:  blender -P "this file.py"

The script makes a new scene, so nothing you already have is touched. Everything is in metres.
Every object carries how it was measured: select it and look under Object Properties > Custom Properties,
or open the text block "Cutaway evidence" in the Text Editor.

Made with Cutaway, free on the App Store. Inspired by blender-anything (MIT).
"""
import bpy, bmesh, json, math
from mathutils import Vector

PAYLOAD = json.loads(r'''__CUTAWAY_ROOM_JSON__''')
ROOM = PAYLOAD["room"]
WALL_THICKNESS = 0.10

COLOURS = {  # sRGB 0-255, soft "architectural model" palette
    "wall": (238, 234, 226), "floor": (205, 178, 140), "door": (160, 118, 84), "glass": (190, 220, 235),
    "storage": (196, 172, 140), "fridge": (226, 230, 232), "stove": (90, 92, 96), "bed": (150, 170, 200),
    "sink": (214, 220, 224), "washer": (226, 230, 232), "toilet": (240, 240, 238), "bathtub": (240, 240, 238),
    "oven": (90, 92, 96), "dishwasher": (200, 204, 208), "table": (176, 132, 92), "sofa": (120, 140, 160),
    "chair": (170, 120, 90), "fireplace": (150, 110, 100), "tv": (40, 40, 44), "stairs": (180, 160, 130),
    "box": (180, 180, 186), "planned": (255, 199, 44),
}


def srgb(c):
    f = lambda v: v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (f(c[0] / 255), f(c[1] / 255), f(c[2] / 255), 1.0)


_mats = {}


def material(key, rough=0.65, glass=False):
    if key in _mats:
        return _mats[key]
    m = bpy.data.materials.new(f"Cutaway {key}")
    rgba = srgb(COLOURS.get(key, COLOURS["box"]))
    m.diffuse_color = rgba                      # what Solid view shows
    try:
        m.use_nodes = True
    except Exception:
        pass
    bsdf = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if m.node_tree else None
    if bsdf:
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = 0.05 if glass else rough
        if glass:
            for name in ("Transmission Weight", "Transmission"):
                if name in bsdf.inputs:
                    bsdf.inputs[name].default_value = 1.0
                    break
    _mats[key] = m
    return m


# ---------------------------------------------------------------- plan helpers (x right, y down, metres)
def pt(p):
    return (p["x"], p["y"])


def inside(poly, x, y):
    hit = False
    for (x1, y1), (x2, y2) in zip(poly, poly[1:] + poly[:1]):
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            hit = not hit
    return hit


def to_blender(x, y, z):
    """Plan (x right, y down) and height -> Blender (x right, y away from you, z up)."""
    return (x, -y, z)


def wall_pieces(wall, openings):
    a, b = pt(wall["a"]), pt(wall["b"])
    L, H = math.dist(a, b), wall["height"]
    cuts = sorted((max(0.0, o["offset"] - o["width"] / 2), min(L, o["offset"] + o["width"] / 2),
                   max(0.0, o["bottom"]), min(H, o["bottom"] + o["height"])) for o in openings)
    pieces, u = [], 0.0
    for u0, u1, lo, hi in cuts:
        if u1 - u0 < 0.01:
            continue
        if u0 > u + 1e-3:
            pieces.append((u, u0, 0.0, H))
        u0 = max(u0, u)
        if u1 > u0:
            if lo > 1e-3:
                pieces.append((u0, u1, 0.0, lo))
            if hi < H - 1e-3:
                pieces.append((u0, u1, hi, H))
        u = max(u, u1)
    if u < L - 1e-3:
        pieces.append((u, L, 0.0, H))
    return pieces


def frame_of(wall, floor, centre):
    """Unit direction along the wall, and the unit normal that points out of the room."""
    (ax, ay), (bx, by) = pt(wall["a"]), pt(wall["b"])
    L = math.dist((ax, ay), (bx, by)) or 1.0
    d = ((bx - ax) / L, (by - ay) / L)
    n = (-d[1], d[0])
    mx, my = (ax + bx) / 2, (ay + by) / 2
    if len(floor) >= 3:
        if inside(floor, mx + n[0] * 0.05, my + n[1] * 0.05):
            n = (-n[0], -n[1])
    elif (mx - centre[0]) * n[0] + (my - centre[1]) * n[1] < 0:
        n = (-n[0], -n[1])
    return d, n


def corner_posts(walls, floor, centre):
    """Fill the notch where two walls meet at an outside corner: {wall index: [8 corners, ...]}."""
    ends, out = [], {}
    for i, w in enumerate(walls):
        _, n = frame_of(w, floor, centre)
        ends += [(pt(w["a"]), n, w["height"], i), (pt(w["b"]), n, w["height"], i)]
    for j in range(len(ends)):
        for k in range(j + 1, len(ends)):
            (p1, n1, h1, i1), (p2, n2, h2, i2) = ends[j], ends[k]
            if i1 == i2 or math.dist(p1, p2) > 0.15 or abs(n1[0] * n2[1] - n1[1] * n2[0]) < 0.3:
                continue
            cx, cy = (p1[0] + p2[0]) / 2, (p1[1] + p2[1]) / 2
            T = WALL_THICKNESS
            box = [to_blender(cx + n1[0] * s + n2[0] * t, cy + n1[1] * s + n2[1] * t, z)
                   for z in (0.0, min(h1, h2)) for s, t in ((0, 0), (T, 0), (T, T), (0, T))]
            out.setdefault(i1, []).append(box)
    return out


def slab(origin, d, n, u0, u1, z0, z1, t0, t1):
    """Eight corners of a box spanning u along the wall, z up, and t across it."""
    ox, oy = origin
    out = []
    for z in (z0, z1):
        for u, t in ((u0, t0), (u1, t0), (u1, t1), (u0, t1)):
            out.append(to_blender(ox + d[0] * u + n[0] * t, oy + d[1] * u + n[1] * t, z))
    return out


BOX_FACES = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]


def mesh_object(name, boxes, mat, coll):
    verts, faces = [], []
    for corners in boxes:
        k = len(verts)
        verts += corners
        faces += [tuple(k + i for i in f) for f in BOX_FACES]
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.validate()
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    coll.objects.link(ob)
    return ob


def basis(evidence, planned=False, what="item"):
    if planned:
        return "your planned size (not measured)"
    src = ROOM.get("source", "lidar")
    if src == "traced":
        return {"measured": "corners tapped in AR", "estimated": "set by hand or typical size",
                "guessed": "not seen; check it"}[evidence]
    if src == "shared":
        return {"measured": "measured by whoever shared it", "estimated": "estimated by their scan",
                "guessed": "a guess in their scan"}[evidence]
    return {"measured": "LiDAR scan, high confidence", "estimated": "LiDAR scan, medium confidence",
            "guessed": "LiDAR scan, low confidence; check it"}[evidence]


def tag(ob, evidence, basis_text, size=None, error=None):
    """As blender-anything's evidence(): how we know, and the standard error in metres where there is one."""
    ob["evidence"] = evidence
    ob["basis"] = basis_text
    if size:
        ob["size_cm"] = " x ".join(f"{v * 100:.0f}" for v in size)
    if error is not None:
        ob["error_cm"] = round(error * 100, 1)
    return ob


# ---------------------------------------------------------------- build
def build():
    title = ROOM.get("name") or "Room"
    scene = bpy.data.scenes.new(f"Cutaway - {title}")
    scene.unit_settings.system = "IMPERIAL" if PAYLOAD.get("units") == "imperial" else "METRIC"
    scene.render.resolution_x, scene.render.resolution_y = 1600, 1200
    try:
        bpy.context.window.scene = scene
    except Exception:
        pass

    world = bpy.data.worlds.new(f"Cutaway sky - {title}")
    scene.world = world
    world.color = (0.82, 0.84, 0.88)
    try:
        world.use_nodes = True
        bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
        bg.inputs[0].default_value = (0.82, 0.84, 0.88, 1)
        bg.inputs[1].default_value = 0.9
    except Exception:
        pass

    root = bpy.data.collections.new(f"Cutaway - {title}")
    scene.collection.children.link(root)
    colls = {}
    for key in ("Floor", "Walls", "Doors and windows", "Furniture", "Planned (will it fit)", "Camera and light"):
        c = bpy.data.collections.new(key)
        root.children.link(c)
        colls[key] = c

    floor = [pt(p) for p in ROOM.get("floor", [])]
    walls = ROOM.get("walls", [])
    ends = [pt(w["a"]) for w in walls] + [pt(w["b"]) for w in walls]
    allpts = floor or ends or [(0.0, 0.0)]
    centre = (sum(p[0] for p in allpts) / len(allpts), sum(p[1] for p in allpts) / len(allpts))
    height = ROOM.get("height", 2.5)
    rows = []

    # floor
    if len(floor) >= 3:
        verts = [to_blender(x, y, 0.0) for x, y in floor]
        area2 = sum(verts[i][0] * verts[(i + 1) % len(verts)][1] - verts[(i + 1) % len(verts)][0] * verts[i][1]
                    for i in range(len(verts)))
        if area2 < 0:
            verts.reverse()
        me = bpy.data.meshes.new("Floor")
        me.from_pydata(verts, [], [tuple(range(len(verts)))])
        me.materials.append(material("floor", 0.55))
        ob = bpy.data.objects.new("Floor", me)
        colls["Floor"].objects.link(ob)
        s = ob.modifiers.new("Thickness", "SOLIDIFY")
        s.thickness = 0.05
        s.offset = -1.0
        tag(ob, "measured" if ROOM.get("source") != "shared" else "estimated", "outline of the scanned floor")
        rows.append(ob)

    # walls, doors, windows
    openings = ROOM.get("openings", [])
    posts = corner_posts(walls, floor, centre)
    door_n = win_n = 0
    for i, w in enumerate(walls):
        mine = [o for o in openings if o.get("wall") == i]
        d, n = frame_of(w, floor, centre)
        a = pt(w["a"])
        boxes = [slab(a, d, n, u0, u1, z0, z1, 0.0, WALL_THICKNESS) for u0, u1, z0, z1 in wall_pieces(w, mine)]
        boxes += posts.get(i, [])
        if boxes:
            ob = mesh_object(f"Wall {i + 1}", boxes, material("wall", 0.8), colls["Walls"])
            L = math.dist(pt(w["a"]), pt(w["b"]))
            rows.append(tag(ob, w["evidence"], basis(w["evidence"]), (L, w["height"]), w.get("error")))
        for o in mine:
            u0, u1 = o["offset"] - o["width"] / 2, o["offset"] + o["width"] / 2
            z0, z1 = o["bottom"], o["bottom"] + o["height"]
            if o["kind"] == "door":
                door_n += 1
                c = WALL_THICKNESS / 2
                ob = mesh_object(f"Door {door_n}", [slab(a, d, n, u0 + 0.01, u1 - 0.01, z0, z1 - 0.01, c - 0.02, c + 0.02)],
                                 material("door", 0.5), colls["Doors and windows"])
            elif o["kind"] == "window":
                win_n += 1
                c = WALL_THICKNESS / 2
                ob = mesh_object(f"Window {win_n}", [slab(a, d, n, u0, u1, z0, z1, c - 0.006, c + 0.006)],
                                 material("glass", glass=True), colls["Doors and windows"])
            else:
                continue
            ob["wall"] = i + 1
            rows.append(tag(ob, o["evidence"], basis(o["evidence"]), (o["width"], o["height"]), o.get("error")))

    # furniture and planned items
    for it in ROOM.get("items", []):
        planned = bool(it.get("planned"))
        w, dpt, h = it["width"], it["depth"], it["height"]
        hx, hy, hz = w / 2, dpt / 2, h / 2
        corners = [(sx * hx, sy * hy, sz * hz) for sz in (-1, 1) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        key = "planned" if planned else it.get("kind", "box")
        coll = colls["Planned (will it fit)" if planned else "Furniture"]
        ob = mesh_object(it.get("label") or it.get("kind", "Item").title(), [corners], material(key, 0.6), coll)
        ob.location = to_blender(it["x"], it["y"], it.get("bottom", 0.0) + hz)
        ob.rotation_euler = (0.0, 0.0, -it.get("angle", 0.0))
        bev = ob.modifiers.new("Soft edges", "BEVEL")
        bev.width = min(0.015, min(w, dpt, h) / 4)
        bev.segments = 2
        ob["kind"] = it.get("kind", "box")
        ev = "estimated" if planned else it.get("evidence", "estimated")
        rows.append(tag(ob, ev, basis(ev, planned), (w, dpt, h), None if planned else it.get("error")))

    # light and a dollhouse camera that frames the whole room
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.5
    sun_data.angle = math.radians(6)
    sun = bpy.data.objects.new("Sun", sun_data)
    sun.rotation_euler = (math.radians(38), 0.0, math.radians(150))
    colls["Camera and light"].objects.link(sun)

    radius = max([math.dist(centre, p) for p in allpts] + [1.0]) + 0.3
    cam_data = bpy.data.cameras.new("Dollhouse camera")
    cam_data.lens = 30
    cam_data.clip_start = 0.05
    cam_data.clip_end = 500
    aspect = scene.render.resolution_y / scene.render.resolution_x
    half_v = math.atan(math.tan(math.atan(18 / cam_data.lens)) * aspect)
    dist = radius / math.sin(half_v) * 0.86
    el, az = math.radians(58), math.radians(235)
    target = Vector(to_blender(centre[0], centre[1], height * 0.3))
    cam = bpy.data.objects.new("Dollhouse camera", cam_data)
    cam.location = target + Vector((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el))) * dist
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    colls["Camera and light"].objects.link(cam)
    scene.camera = cam

    # evidence table, as in blender-anything: measured, estimated or guessed, and how we know
    order = ["measured", "estimated", "guessed"]
    counts = {k: sum(1 for o in rows if o.get("evidence") == k) for k in order}
    text = bpy.data.texts.new("Cutaway evidence")
    text.write(f"# {title}\n\n")
    text.write(", ".join(f"{counts[k]} {k}" for k in order) + "\n\n")
    check = ROOM.get("tapeCheck")
    if check:
        text.write(f"Scale checked with a tape: {check['what']} {check['tape'] * 100:.1f} cm, Cutaway had {check['app'] * 100:.1f} cm"
                   + (" (room corrected to match)" if check.get("applied") else "") + "\n")
    if ROOM.get("closure") is not None:
        text.write(f"Drift found on returning to the first corner: {ROOM['closure'] * 100:.1f} cm, shared out between the walls\n")
    text.write("\n| object | status | how we know | size (cm) | ± (cm) |\n|---|---|---|---|---|\n")
    for o in sorted(rows, key=lambda o: (order.index(o.get("evidence", "guessed")), o.name)):
        err = o.get("error_cm")
        text.write(f"| {o.name} | {o.get('evidence')} | {o.get('basis', '')} | {o.get('size_cm', '')} | {'' if err is None else err} |\n")
    print(f"Cutaway: built '{title}' with {len(rows)} objects ({counts}). Press F12 to render the dollhouse view.")
    return scene


build()

"""Checks the Blender export that uses blender-anything's kit: builds the folder the app would make for the example
flat (with a bed and a T. rex added), runs its script in Blender (the bpy module), and checks what it made.

    pip install bpy && python3 tools/test_blender_kit_export.py
"""
import json, os, runpy, shutil, sys, tempfile, uuid
REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RES = os.path.join(REPO, "ios", "Cutaway", "Resources")
LIB = json.load(open(os.path.join(RES, "Library", "library.json")))["items"]
BY_ID = {i["id"]: i for i in LIB}


def model_for(kind, w, d, h):          # mirrors Library.model(for:) in the app
    lo, hi = min(w, d), max(w, d)
    if kind == "bed": return "bed-bunk" if h > 1.3 else ("bed-single" if lo < 1.15 else "bed-double")
    if kind == "sofa": return "sofa-corner" if hi > 2.4 and lo > 1.3 else ("sofa-two" if hi < 1.8 else "sofa-three")
    if kind == "chair": return "armchair" if hi > 0.7 else ("chair-office" if h > 1.0 else "chair-dining")
    if kind == "table": return "table-side" if h < 0.5 else ("table-round" if abs(w - d) < 0.12 else ("desk" if h < 0.8 and lo < 0.75 else "table-dining"))
    if kind == "storage":
        if h > 1.6: return "bookcase" if lo < 0.4 else "wardrobe"
        if h < 0.62: return "tv-unit" if hi > 1.0 else "bedside"
        return "sideboard" if hi > 1.2 else "drawers"
    return {"fridge": "fridge", "stove": "range" if hi > 0.8 else "cooker", "oven": "range" if hi > 0.8 else "cooker",
            "washer": "washer", "toilet": "toilet", "bathtub": "bath", "dishwasher": "kitchen-unit", "fireplace": "fireplace"}.get(kind)


def main():
    room = json.load(open(os.path.join(RES, "sample_room.json")))
    for it in room["items"]: it.setdefault("id", str(uuid.uuid4()).upper())
    room["items"] += [
        {"id": str(uuid.uuid4()).upper(), "kind": "bed", "label": "King (UK)", "x": room["floor"][0]["x"] + 1.4, "y": room["floor"][0]["y"] + 1.3,
         "bottom": 0, "width": 1.6, "depth": 2.1, "height": 1.0, "angle": 0, "evidence": "estimated", "planned": True, "model": "bed-double"},
        {"id": str(uuid.uuid4()).upper(), "kind": "box", "label": "T. rex", "x": room["floor"][0]["x"] + 2.5, "y": room["floor"][0]["y"] + 2.5,
         "bottom": 0, "width": 1.0, "depth": 2.3, "height": 1.6, "angle": 0.6, "evidence": "estimated", "planned": True, "model": "trex"},
    ]
    models, library = {}, {}
    for it in room["items"]:
        mid = it.get("model") or model_for(it["kind"], it["width"], it["depth"], it["height"])
        if mid and mid in BY_ID:
            models[it["id"]] = mid
            e = BY_ID[mid]; library[mid] = {"fit": e["fit"], "size": e["size"], "yaw": e.get("yaw", 0)}
    out = tempfile.mkdtemp(prefix="cutaway-kit-")
    os.makedirs(os.path.join(out, "models"))
    for mid in library: shutil.copy(os.path.join(RES, "Library", mid + ".glb"), os.path.join(out, "models"))
    shutil.copy(os.path.join(RES, "kit.py"), out)
    payload = json.dumps({"app": "Cutaway", "version": 2, "units": "metric", "room": room, "models": models, "library": library},
                         sort_keys=True).replace("'", "\\u0027")
    script = open(os.path.join(RES, "blender_room_kit.py")).read().replace("__CUTAWAY_ROOM_JSON__", payload)
    path = os.path.join(out, "Rebuild Example flat.py")
    open(path, "w").write(script)
    runpy.run_path(path, run_name="__main__")
    import bpy
    names = [o.name for o in bpy.data.objects]
    tagged = [o for o in bpy.data.objects if o.get("evidence")]
    ev = open(os.path.join(out, "evidence.md")).read()
    assert os.path.exists(os.path.join(out, (room.get("name") or "Room") + ".blend")), "no .blend saved"
    assert any(n.startswith("Wall 1") for n in names), names[:10]
    assert "T. rex" in names and "King (UK)" in names, [n for n in names if "rex" in n or "King" in n]
    assert len(tagged) >= len(room["walls"]) + len(room["items"]), (len(tagged), len(room["walls"]), len(room["items"]))
    assert "UNTAGGED" in ev and "| object | status |" in ev
    print("BLENDER KIT EXPORT OK:", len(names), "objects,", len(tagged), "with evidence,", len(models), "library models")
    print(ev.splitlines()[2])


if __name__ == "__main__":
    main()

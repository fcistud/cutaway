"""Reference implementation of Cutaway's room format and share-link codec.

The iPhone app (Swift) and the web viewer (JavaScript) both follow this file.
Tests in this folder use it to check that the three agree.

Room JSON (what the app stores, and what the Blender export embeds), metres:
    {"id", "name", "created", "source", "height",
     "floor": [{"x","y"}...],                       plan coordinates: x right, y down (= ARKit z)
     "walls": [{"a":{"x","y"}, "b":{...}, "height", "evidence"}],
     "openings": [{"kind": door|window|opening, "wall", "offset", "width", "bottom", "height", "evidence"}],
     "items": [{"id", "kind", "label", "x", "y", "bottom", "width", "depth", "height", "angle", "evidence", "planned"}]}

Share link: https://<site>/r/#1.<base64url(deflate-raw(compact JSON))>
Compact JSON, centimetres as integers:
    {"n": name, "h": height,
     "f": [x0, y0, x1, y1, ...],
     "w": [[ax, ay, bx, by, h, e], ...],
     "o": [[kind, wall, offset, width, bottom, height, e], ...],
     "i": [[kind, x, y, bottom, width, depth, height, angle_deg, e, planned, label?], ...]}
"""
import base64, json, math, os, sys, uuid, zlib

EVIDENCE = ["measured", "estimated", "guessed"]
OPENING_KINDS = ["door", "window", "opening"]
# Order is part of the link format: only ever append.
ITEM_KINDS = ["storage", "fridge", "stove", "bed", "sink", "washer", "toilet", "bathtub", "oven",
              "dishwasher", "table", "sofa", "chair", "fireplace", "tv", "stairs", "box"]
ITEM_TITLES = {"storage": "Storage", "fridge": "Fridge", "stove": "Stove", "bed": "Bed", "sink": "Sink",
               "washer": "Washer", "toilet": "Toilet", "bathtub": "Bath", "oven": "Oven",
               "dishwasher": "Dishwasher", "table": "Table", "sofa": "Sofa", "chair": "Chair",
               "fireplace": "Fireplace", "tv": "TV", "stairs": "Stairs", "box": "Box"}


def cm(v):
    return int(round(v * 100))


def to_compact(room):
    c = {"h": cm(room["height"]),
         "f": [cm(v) for p in room["floor"] for v in (p["x"], p["y"])],
         "w": [[cm(w["a"]["x"]), cm(w["a"]["y"]), cm(w["b"]["x"]), cm(w["b"]["y"]), cm(w["height"]),
                EVIDENCE.index(w["evidence"])] for w in room["walls"]],
         "o": [[OPENING_KINDS.index(o["kind"]), o["wall"], cm(o["offset"]), cm(o["width"]), cm(o["bottom"]),
                cm(o["height"]), EVIDENCE.index(o["evidence"])] for o in room["openings"]],
         "i": []}
    if room.get("name"):
        c["n"] = room["name"]
    for it in room["items"]:
        row = [ITEM_KINDS.index(it["kind"]), cm(it["x"]), cm(it["y"]), cm(it["bottom"]), cm(it["width"]),
               cm(it["depth"]), cm(it["height"]), int(round(math.degrees(it["angle"]))) % 360,
               EVIDENCE.index(it["evidence"]), 1 if it["planned"] else 0]
        if it["planned"] or it["label"] != ITEM_TITLES[it["kind"]]:
            row.append(it["label"])
        c["i"].append(row)
    return c


def from_compact(c):
    m = lambda v: v / 100.0
    f = c.get("f", [])
    room = {"name": c.get("n", "Shared room"), "height": m(c.get("h", 250)),
            "floor": [{"x": m(f[i]), "y": m(f[i + 1])} for i in range(0, len(f) - 1, 2)],
            "walls": [{"a": {"x": m(w[0]), "y": m(w[1])}, "b": {"x": m(w[2]), "y": m(w[3])},
                       "height": m(w[4]), "evidence": EVIDENCE[w[5]]} for w in c.get("w", [])],
            "openings": [{"kind": OPENING_KINDS[o[0]], "wall": o[1], "offset": m(o[2]), "width": m(o[3]),
                          "bottom": m(o[4]), "height": m(o[5]), "evidence": EVIDENCE[o[6]]} for o in c.get("o", [])],
            "items": []}
    for r in c.get("i", []):
        kind = ITEM_KINDS[r[0]] if r[0] < len(ITEM_KINDS) else "box"
        room["items"].append({"kind": kind, "x": m(r[1]), "y": m(r[2]), "bottom": m(r[3]), "width": m(r[4]),
                              "depth": m(r[5]), "height": m(r[6]), "angle": math.radians(r[7]),
                              "evidence": EVIDENCE[r[8]], "planned": bool(r[9]),
                              "label": r[10] if len(r) > 10 else ITEM_TITLES[kind]})
    return room


def encode_link(room):
    raw = json.dumps(to_compact(room), separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    co = zlib.compressobj(9, zlib.DEFLATED, -15)               # raw DEFLATE, as Apple's .zlib produces
    data = co.compress(raw) + co.flush()
    return "1." + base64.urlsafe_b64encode(data).decode("ascii").rstrip("=")


def decode_link(s):
    s = s.split("#", 1)[-1]
    assert s.startswith("1."), "unknown link version"
    b = s[2:]
    data = base64.urlsafe_b64decode(b + "=" * (-len(b) % 4))
    return json.loads(zlib.decompress(data, -15).decode("utf-8"))


# ---------------------------------------------------------------- geometry shared by every renderer
def wall_pieces(wall, openings, thickness=0.1):
    """Split a wall into solid pieces around its openings: list of (u0, u1, z0, z1) along the wall."""
    L = math.dist((wall["a"]["x"], wall["a"]["y"]), (wall["b"]["x"], wall["b"]["y"]))
    H = wall["height"]
    cuts = []
    for o in openings:
        u0, u1 = max(0.0, o["offset"] - o["width"] / 2), min(L, o["offset"] + o["width"] / 2)
        if u1 - u0 > 0.01:
            cuts.append((u0, u1, max(0.0, o["bottom"]), min(H, o["bottom"] + o["height"])))
    cuts.sort()
    pieces, u = [], 0.0
    for u0, u1, b, t in cuts:
        if u0 > u + 1e-3:
            pieces.append((u, u0, 0.0, H))
        u0 = max(u0, u)
        if u1 > u0:
            if b > 1e-3:
                pieces.append((u0, u1, 0.0, b))
            if t < H - 1e-3:
                pieces.append((u0, u1, t, H))
        u = max(u, u1)
    if u < L - 1e-3:
        pieces.append((u, L, 0.0, H))
    return pieces


def polygon_area(pts):
    return abs(sum(p["x"] * q["y"] - q["x"] * p["y"] for p, q in zip(pts, pts[1:] + pts[:1]))) / 2


def sample_room():
    """The room bundled with the app (and shown on the website): a small L-shaped flat."""
    P = [(0, 0), (5.4, 0), (5.4, 3.2), (3.6, 3.2), (3.6, 4.6), (0, 4.6)]
    cx, cy = 2.7, 2.3
    pt = lambda x, y: {"x": round(x - cx, 3), "y": round(y - cy, 3)}
    H = 2.55
    walls = [{"a": pt(*P[i]), "b": pt(*P[(i + 1) % 6]), "height": H, "evidence": "measured"} for i in range(6)]
    walls[3]["evidence"] = "estimated"
    openings = [
        {"kind": "window", "wall": 0, "offset": 1.5, "width": 1.4, "bottom": 0.85, "height": 1.35, "evidence": "measured"},
        {"kind": "window", "wall": 0, "offset": 4.2, "width": 1.0, "bottom": 0.95, "height": 1.25, "evidence": "measured"},
        {"kind": "door", "wall": 4, "offset": 0.9, "width": 0.85, "bottom": 0.0, "height": 2.05, "evidence": "measured"},
        {"kind": "door", "wall": 3, "offset": 0.7, "width": 0.8, "bottom": 0.0, "height": 2.0, "evidence": "estimated"},
    ]
    q = math.pi / 2
    raw = [  # kind, x, y, bottom, w, d, h, angle, evidence, label
        ("sofa", 0.50, 2.40, 0, 2.10, 0.92, 0.85, q, "measured", None),
        ("table", 1.45, 2.40, 0, 1.00, 0.55, 0.42, q, "estimated", "Coffee table"),
        ("storage", 2.55, 2.40, 0, 1.60, 0.40, 0.50, q, "measured", "TV stand"),
        ("tv", 2.55, 2.40, 0.50, 1.23, 0.08, 0.72, -q, "measured", None),
        ("sink", 4.05, 0.31, 0, 0.80, 0.62, 0.90, 0, "measured", None),
        ("stove", 4.85, 0.31, 0, 0.60, 0.62, 0.90, 0, "measured", None),
        ("fridge", 5.06, 1.05, 0, 0.60, 0.65, 1.85, -q, "measured", None),
        ("table", 4.30, 2.30, 0, 1.20, 0.80, 0.75, 0, "measured", "Dining table"),
        ("chair", 3.95, 1.68, 0, 0.45, 0.50, 0.90, 0, "estimated", None),
        ("chair", 4.65, 1.68, 0, 0.45, 0.50, 0.90, 0, "estimated", None),
        ("chair", 3.95, 2.92, 0, 0.45, 0.50, 0.90, math.pi, "estimated", None),
        ("chair", 4.65, 2.92, 0, 0.45, 0.50, 0.90, math.pi, "guessed", None),
        ("storage", 1.00, 4.42, 0, 0.80, 0.30, 1.80, 0, "guessed", "Bookshelf"),
        ("chair", 2.00, 3.85, 0, 0.85, 0.85, 0.90, 0, "estimated", "Armchair"),   # the one you're trying
    ]
    items = []
    for i, (k, x, y, b, w, d, h, a, e, label) in enumerate(raw):
        items.append({"id": str(uuid.UUID(int=0x5A4D0000 + i)).upper(), "kind": k, "label": label or ITEM_TITLES[k],
                      "x": round(x - cx, 3), "y": round(y - cy, 3), "bottom": b, "width": w, "depth": d, "height": h,
                      "angle": round(a, 5), "evidence": e, "planned": label == "Armchair"})
    return {"id": "6F1C2B9E-0D8A-4C1E-9A65-2B7E1D3C4A50", "name": "Example flat", "created": 788000000.0,
            "source": "sample", "height": H, "floor": [pt(*p) for p in P], "walls": walls,
            "openings": openings, "items": items}


def write_samples(root):
    """The example flat as the app bundles it (sample_room.json) and as the website shows it (sample.js)."""
    import json as _json
    r = sample_room()
    with open(os.path.join(root, "ios", "Cutaway", "Resources", "sample_room.json"), "w") as f:
        _json.dump(r, f, indent=1)
    with open(os.path.join(root, "docs", "assets", "sample.js"), "w") as f:
        f.write("// The example flat bundled with the app, as a share link. Generated by tools/cutaway_ref.py.\n")
        f.write(f'export const SAMPLE_LINK = "{encode_link(r)}";\n')


if __name__ == "__main__":
    r = sample_room()
    link = encode_link(r)
    print("area", round(polygon_area(r["floor"]), 2), "m2; link chars", len(link))
    print(link)
    if "--write" in sys.argv:
        write_samples(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        print("wrote sample_room.json and sample.js")

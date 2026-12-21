"""Reference for the app's DimensionParser (ios/Cutaway/Model/Products.swift): reading a product's size from the
words on a shop page or a screenshot. Run it to check the cases; make_swift_tests.py turns them into Swift tests."""
import re

NUM = r"(\d+(?:[.,]\d+)?)"
UNIT = r"""(mm|cm|cms|m(?![a-z])|metres|meters|millimetres|millimeters|centimetres|centimeters|in\.?(?![a-z])|inch(?:es)?|"|''|”|″|ft|feet)"""
LABEL = r"(width|depth|height|length|w|d|h|l)(?![a-wyz])"


def unit(u):
    if not u: return None
    u = u.strip().lower()
    table = {"mm": .001, "millimetres": .001, "millimeters": .001, "cm": .01, "cms": .01, "centimetres": .01, "centimeters": .01,
             "m": 1, "metres": 1, "meters": 1, "metre": 1, "meter": 1, '"': .0254, "''": .0254, "”": .0254, "″": .0254,
             "in": .0254, "in.": .0254, "inch": .0254, "inches": .0254, "'": .3048, "ft": .3048, "feet": .3048, "foot": .3048}
    return table.get(u)


def number(s): return float(s.replace(",", "."))


def first_unit(t):
    m = re.search(r"(?i)\d\s*" + UNIT, t)
    if m: return unit(m.group(1))
    m = re.search(r"(?i)\((mm|cm|m|in|inches)\)|\bin (mm|cm|inches)\b", t)
    if m: return unit(m.group(1) or m.group(2))
    return None


def labelled(t):
    s = {}
    run = first_unit(t)
    def take(k, v):
        if k == "l":
            if "w" not in s: s["w"] = v
            elif "d" not in s: s["d"] = v
        elif k not in s: s[k] = v
    before = r"(?i)\b" + LABEL + r"(?:(?!\bx\b)[^0-9\n]){0,24}?" + NUM + r"\s*" + UNIT + "?"
    after = r"(?i)" + NUM + r"\s*" + UNIT + r"?\s*" + LABEL
    for pattern, label_first in ((before, True), (after, False)):
        for m in re.finditer(pattern, t):
            label = (m.group(1) if label_first else m.group(3)).lower()
            v = number(m.group(2) if label_first else m.group(1))
            k = unit(m.group(3) if label_first else m.group(2)) or run
            if k is None: continue
            metres = v * k
            if not (0.02 < metres < 8): continue
            take(label[0], metres)
        if len(s) == 3: break
    return s


def order_near(text):
    t = text.upper().replace(" ", "")
    m = re.search(r"[LWDH]X[LWDH]X[LWDH]", t)
    return [c for c in m.group(0) if c != "X"] if m else None


def triple(t):
    pattern = r"(?i)" + NUM + r"\s*" + UNIT + r"?\s*x\s*" + NUM + r"\s*" + UNIT + r"?\s*x\s*" + NUM + r"\s*" + UNIT + "?"
    for m in re.finditer(pattern, t):
        a, b, c = number(m.group(1)), number(m.group(3)), number(m.group(5))
        tail = t[m.end():m.end() + 40]; head = t[max(0, m.start() - 40):m.start()]
        k = unit(m.group(6)) or unit(m.group(4)) or unit(m.group(2)) or first_unit(tail) or first_unit(t)
        if k is None: continue
        v = [a * k, b * k, c * k]
        if not all(0.02 < x < 8 for x in v): continue
        order = order_near(tail) or order_near(head)
        if order:
            s = {}
            for i, key in enumerate(order):
                if key == "W": s["d" if "L" in order else "w"] = v[i]
                elif key == "L": s["w"] = v[i]
                elif key == "D": s["d"] = v[i]
                elif key == "H": s["h"] = v[i]
            if len(s) == 3: return s
        return {"w": v[0], "d": v[1], "h": v[2]}
    return None


def pair(t):
    pattern = r"(?i)" + NUM + r"\s*" + UNIT + r"?\s*x\s*" + NUM + r"\s*" + UNIT + "?"
    for m in re.finditer(pattern, t):
        a, b = number(m.group(1)), number(m.group(3))
        tail = t[m.end():m.end() + 20]
        k = unit(m.group(4)) or unit(m.group(2)) or first_unit(tail) or (0.01 if a >= 50 and b >= 50 else None)
        if k is None: continue
        x, y = a * k, b * k
        if 0.2 < x < 8 and 0.2 < y < 8: return {"w": x, "d": y}
    return None


def parse(text):
    t = text.replace("\u00a0", " ").replace("×", "x")
    s = labelled(t)
    if len(s) == 3: return s
    tr = triple(t)
    if tr:
        if len(s) <= 1: return tr               # one labelled number is weaker evidence than a whole run of three
        for k, v in tr.items(): s.setdefault(k, v)
        return s
    if not ("w" in s and "d" in s):
        p = pair(t)
        if p:
            for k, v in p.items(): s.setdefault(k, v)
    return s


CASES = [
    ("Width: 200 cm Depth: 90 cm Height: 85 cm", (2.0, 0.9, 0.85)),
    ("W 200 x D 90 x H 85 cm", (2.0, 0.9, 0.85)),
    ("H85 x W200 x D95cm", (2.0, 0.95, 0.85)),
    ("Overall: 33'' H x 89'' W x 38'' D", (2.2606, 0.9652, 0.8382)),
    ('Product Dimensions: 35"D x 80"W x 34"H', (2.032, 0.889, 0.8636)),
    ("80 x 35 x 34 inches (L x W x H)", (2.032, 0.889, 0.8636)),
    ("Item dimensions L x W x H: 80 x 35 x 34 inches", (2.032, 0.889, 0.8636)),
    ("200 x 90 x 85 cm", (2.0, 0.9, 0.85)),
    ("King size 150x200", (1.5, 2.0, None)),
    ("Size: 5 x 8 ft", (1.524, 2.4384, None)),
    ("Width 160cm, Length 200cm", (1.6, 2.0, None)),
    ("Overall Width - Side to Side: 84''", (2.1336, None, None)),
    ("Dimensions (cm): W120 D60 H75", (1.2, 0.6, 0.75)),
    ("Height: 2 m", (None, None, 2.0)),
    ("Size H85, W200, D90cm", (2.0, 0.9, 0.85)),
    ("Mattress size: 135 x 190 cm. Made in Sweden.", (1.35, 1.9, None)),
]


def check():
    bad = 0
    for text, want in CASES:
        got = parse(text)
        g = tuple(round(got[k], 4) if k in got else None for k in "wdh")
        ok = all((a is None and b is None) or (a is not None and b is not None and abs(a - b) < 1e-3) for a, b in zip(g, want))
        print("ok " if ok else "BAD", repr(text), g, "" if ok else f"wanted {want}")
        bad += not ok
    return bad


if __name__ == "__main__":
    raise SystemExit(check())

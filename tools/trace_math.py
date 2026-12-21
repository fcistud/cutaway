"""Reference for the maths behind tracing a room with any iPhone (no LiDAR).

ios/Cutaway/Model/Geometry.swift (squaredUp, wallHit) follows this file line for line,
and ios/CutawayTests checks the Swift against cases generated here.

Plan coordinates: x right, y down the plan (= ARKit z). Heights are above the floor.
"""
import math


def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1])


def add(a, b):
    return (a[0] + b[0], a[1] + b[1])


def mul(a, k):
    return (a[0] * k, a[1] * k)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def area(p):
    if len(p) < 3:
        return 0.0
    s = 0.0
    for i in range(len(p)):
        a, b = p[i], p[(i + 1) % len(p)]
        s += a[0] * b[1] - b[0] * a[1]
    return abs(s) / 2


def segments_intersect(p1, p2, q1, q2):
    r, s = sub(p2, p1), sub(q2, q1)
    den = cross(r, s)
    if abs(den) < 1e-12:
        return False
    t = cross(sub(q1, p1), s) / den
    u = cross(sub(q1, p1), r) / den
    return 1e-6 < t < 1 - 1e-6 and 1e-6 < u < 1 - 1e-6


def self_intersects(p):
    n = len(p)
    for i in range(n):
        for j in range(i + 1, n):
            if j - i <= 1 or (i == 0 and j == n - 1):
                continue
            if segments_intersect(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n]):
                return True
    return False


def main_direction(p):
    """The room's main wall direction: walls at right angles agree once their angles are multiplied by four."""
    sx = sy = 0.0
    n = len(p)
    for i in range(n):
        a, b = p[i], p[(i + 1) % n]
        ang = math.atan2(b[1] - a[1], b[0] - a[0]) * 4
        length = dist(a, b)
        sx += math.cos(ang) * length
        sy += math.sin(ang) * length
    return math.atan2(sy, sx) / 4


def squared_up(p, tolerance=math.radians(7), max_shift=0.3):
    """Square up a hand-traced outline.

    Walls within `tolerance` of a right angle to the room's main direction turn exactly onto it, about their
    midpoints, and each corner moves to where its two walls now meet. Walls further off (a bay, a slanted wall)
    keep their angle. Returns the outline unchanged if a corner would move more than `max_shift` metres, the
    area would change by more than a tenth, or the outline would cross itself.
    """
    n = len(p)
    if n < 3:
        return list(p)
    main = main_direction(p)
    lines = []
    for i in range(n):
        a, b = p[i], p[(i + 1) % n]
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        q = (ang - main) / (math.pi / 2)
        k = round_half_away(q)
        off = (q - k) * (math.pi / 2)
        snapped = main + k * (math.pi / 2) if abs(off) <= tolerance else ang
        lines.append((mul(add(a, b), 0.5), (math.cos(snapped), math.sin(snapped))))
    out = []
    for j in range(n):
        m1, d1 = lines[(j + n - 1) % n]     # the wall that ends at corner j
        m2, d2 = lines[j]                   # the wall that starts there
        den = cross(d1, d2)
        if abs(den) < 0.2:                  # nearly straight on: keep the corner, moved onto both walls
            c = p[j]
            c1 = add(m1, mul(d1, dot(sub(c, m1), d1)))
            c2 = add(m2, mul(d2, dot(sub(c, m2), d2)))
            out.append(mul(add(c1, c2), 0.5))
        else:
            t = cross(sub(m2, m1), d2) / den
            out.append(add(m1, mul(d1, t)))
    if any(dist(out[j], p[j]) > max_shift for j in range(n)):
        return list(p)
    a0, a1 = area(p), area(out)
    if a0 <= 0 or abs(a1 - a0) / a0 > 0.1:
        return list(p)
    if self_intersects(out):
        return list(p)
    return out


def round_half_away(x):
    """Swift's Double.rounded(): halves go away from zero (Python's round() goes to even)."""
    return math.floor(x + 0.5) if x >= 0 else math.ceil(x - 0.5)


def wall_hit(origin, direction, floor_y, outline, margin=0.05):
    """Where the camera's centre line meets the nearest wall of a traced outline.

    origin and direction are ARKit world vectors (x, y up, z). Walls stand on the outline, straight up.
    Returns (wall index, distance along the wall from its first corner, height above the floor, ray distance),
    or None if the ray meets no wall in front of the camera.
    """
    ox, oy, oz = origin
    dx, dy, dz = direction
    o, d = (ox, oz), (dx, dz)
    best = None
    n = len(outline)
    for i in range(n):
        a, b = outline[i], outline[(i + 1) % n]
        length = dist(a, b)
        if length < 1e-6:
            continue
        w = ((b[0] - a[0]) / length, (b[1] - a[1]) / length)
        nrm = (-w[1], w[0])
        nd = dot(nrm, d)
        if abs(nd) < 1e-6:
            continue
        t = dot(nrm, sub(a, o)) / nd
        if t <= 0.05:
            continue
        h = add(o, mul(d, t))
        u = dot(sub(h, a), w)
        if u < -margin or u > length + margin:
            continue
        if best is None or t < best[3]:
            best = (i, max(0.0, min(length, u)), (oy + dy * t) - floor_y, t)
    return best


def opening_from_corners(first, second, height):
    """A door or window from two opposite corners aimed at on the same wall.

    first and second are (wall, u, z) hits. Returns (kind, offset, width, bottom, height, evidence) or an
    error string. Two corners both down at the floor make a door of standard height, marked estimated.
    """
    if first[0] != second[0]:
        return "different walls"
    u0, u1 = sorted((first[1], second[1]))
    z0 = max(0.0, min(first[2], second[2]))
    z1 = min(height, max(first[2], second[2]))
    width = u1 - u0
    if width < 0.25:
        return "too narrow"
    if z1 < 0.12:                               # both corners on the floor: a door, height assumed
        h = min(2.03, height - 0.05)
        return ("door" if width < 2.4 else "opening", (u0 + u1) / 2, width, 0.0, h, "estimated")
    if z1 - z0 < 0.2:
        return "too short"
    if z0 < 0.12:
        return ("door" if width < 2.4 else "opening", (u0 + u1) / 2, width, 0.0, z1, "measured")
    return ("window", (u0 + u1) / 2, width, z0, z1 - z0, "measured")


# ---------------------------------------------------------------- accuracy (after blender-anything)
# Every size gets a standard error, the walk round a room is checked by coming back to where it started, and
# a tape measure beats any scan. ios/Cutaway/Model/Accuracy.swift follows these functions.

def close_loop(corners, returned_to):
    """The surveyor's compass rule. Tapping the first corner again at the end shows how far tracking drifted on the
    way round (the misclosure). Each corner moves back by that drift in proportion to how far along the walk it was
    tapped, so the outline closes exactly. Returns (corners, misclosure length)."""
    if len(corners) < 3:
        return list(corners), 0.0
    e = sub(returned_to, corners[0])
    legs = [dist(corners[i], corners[i - 1]) for i in range(1, len(corners))]
    legs.append(dist(returned_to, corners[-1]))
    total = sum(legs)
    if total < 1e-9:
        return list(corners), math.hypot(*e)
    out = [corners[0]]
    run = 0.0
    for i in range(1, len(corners)):
        run += legs[i - 1]
        out.append(sub(corners[i], mul(e, run / total)))
    return out, math.hypot(*e)


def tap_error(camera_height, distance):
    """Standard error of a corner tapped on the floor: about a quarter of a degree of wobble in the aim, and a
    floor plane 1 cm out, both growing with distance and with how low the ray meets the floor."""
    h = max(0.3, camera_height)
    aim = 0.004 * (h * h + distance * distance) / h
    floor = 0.01 * distance / h
    return math.sqrt(aim * aim + floor * floor + 0.005 * 0.005)


def area_error(p, sigmas):
    """Standard error of a polygon's area from each corner's standard error (first order): moving corner i moves the
    area by half the distance between its two neighbours."""
    n = len(p)
    if n < 3:
        return 0.0
    s = 0.0
    for i in range(n):
        g = 0.5 * dist(p[(i + 1) % n], p[i - 1])
        s += (g * sigmas[i]) ** 2
    return math.sqrt(s)


def match_walls(a, b):
    """Pairs the walls of two measurements of one room by their lengths: the turn and direction round the room that
    make the lengths agree best. Returns, for each wall of a, the index of its wall in b; None if the counts differ."""
    n = len(a)
    if n != len(b) or n == 0:
        return None
    best = None
    for reverse in (False, True):
        order = list(range(n))[::-1] if reverse else list(range(n))
        for s in range(n):
            idx = [order[(i + s) % n] for i in range(n)]
            cost = sum((a[i] - b[idx[i]]) ** 2 for i in range(n))
            if best is None or cost < best[0] - 1e-12:
                best = (cost, idx)
    return best[1]

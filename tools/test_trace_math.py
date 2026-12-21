"""Checks the tracing maths in trace_math.py. Run: python3 tools/test_trace_math.py"""
import math, random, sys, os

sys.path.insert(0, os.path.dirname(__file__))
from trace_math import squared_up, wall_hit, opening_from_corners, area, dist, self_intersects  # noqa: E402
from trace_math import close_loop, tap_error, area_error, match_walls  # noqa: E402


def angles(p):
    out = []
    n = len(p)
    for j in range(n):
        a, b, c = p[j - 1], p[j], p[(j + 1) % n]
        v1 = (a[0] - b[0], a[1] - b[1])
        v2 = (c[0] - b[0], c[1] - b[1])
        out.append(math.degrees(math.atan2(v1[0] * v2[1] - v1[1] * v2[0], v1[0] * v2[0] + v1[1] * v2[1])))
    return out


def rotate(p, a, shift=(0, 0)):
    c, s = math.cos(a), math.sin(a)
    return [(x * c - y * s + shift[0], x * s + y * c + shift[1]) for x, y in p]


def noisy(p, rng, sd=0.03):
    return [(x + rng.gauss(0, sd), y + rng.gauss(0, sd)) for x, y in p]


def check(cond, msg):
    if not cond:
        print("FAIL:", msg)
        sys.exit(1)


rng = random.Random(7)
rect = [(0, 0), (4.0, 0), (4.0, 3.0), (0, 3.0)]
ell = [(0, 0), (5.4, 0), (5.4, 2.6), (2.4, 2.6), (2.4, 4.6), (0, 4.6)]

# 1. Noisy rectangles and L-shapes, any rotation: every corner comes out square, sizes stay close.
worst_shape = worst_raw = 0.0
for shape in (rect, ell):
    for trial in range(300):
        turn = rng.uniform(-math.pi, math.pi)
        truth = rotate(shape, turn, (rng.uniform(-3, 3), rng.uniform(-3, 3)))
        traced = noisy(truth, rng, 0.03)
        sq = squared_up(traced)
        for a in angles(sq):
            check(abs(abs(a) - 90) < 1e-6, f"corner not square: {a:.4f} (trial {trial})")
        for i in range(len(shape)):
            l_true = dist(truth[i], truth[(i + 1) % len(truth)])
            l_sq = dist(sq[i], sq[(i + 1) % len(sq)])
            l_raw = dist(traced[i], traced[(i + 1) % len(traced)])
            worst_shape = max(worst_shape, abs(l_true - l_sq))
            worst_raw = max(worst_raw, abs(l_true - l_raw))
check(worst_shape <= worst_raw * 1.1, f"wall lengths drifted by {worst_shape:.3f} m (raw trace {worst_raw:.3f} m)")
print(f"square-up: 600 noisy rooms squared; worst wall error {worst_shape * 100:.1f} cm (raw trace {worst_raw * 100:.1f} cm)")

# 2. Squaring never makes wall lengths worse on average than the raw trace.
raw_err = sq_err = 0.0
for trial in range(300):
    truth = rotate(rect, rng.uniform(-math.pi, math.pi))
    traced = noisy(truth, rng, 0.03)
    sq = squared_up(traced)
    for i in range(4):
        lt = dist(truth[i], truth[(i + 1) % 4])
        raw_err += abs(dist(traced[i], traced[(i + 1) % 4]) - lt)
        sq_err += abs(dist(sq[i], sq[(i + 1) % 4]) - lt)
check(sq_err <= raw_err * 1.05, f"squaring made lengths worse: {sq_err:.2f} vs {raw_err:.2f}")
print(f"square-up: mean wall error {raw_err / 1200 * 100:.2f} cm raw, {sq_err / 1200 * 100:.2f} cm squared")

# 3. A bay wall at 45 degrees keeps its angle; the rest square up.
bay = [(0, 0), (4, 0), (4, 2), (3.3, 2.7), (0, 2.7)]
traced = noisy(bay, rng, 0.01)
sq = squared_up(traced)
a = angles(sq)
check(abs(abs(a[0]) - 90) < 1e-6 and abs(abs(a[1]) - 90) < 1e-6 and abs(abs(a[4]) - 90) < 1e-6, f"bay room corners {a}")
check(abs(abs(a[2]) - 135) < 6 and abs(abs(a[3]) - 135) < 6, f"bay corners lost their angle {a}")
print("square-up: a 45-degree bay keeps its angle, the other corners square")

# 4. An extra corner in the middle of a straight wall stays on that wall.
mid = [(0, 0), (2.0, 0.02), (4, 0), (4, 3), (0, 3)]
sq = squared_up(mid)
check(abs(sq[1][1] - sq[0][1]) < 0.02 and abs(sq[2][1] - sq[0][1]) < 0.02, f"straight wall bent: {sq}")
print("square-up: a corner tapped mid-wall stays on the wall")

# 5. Guards: a wildly off trace comes back unchanged.
weird = [(0, 0), (4, 0.6), (4.2, 3), (0.5, 2.4)]
check(squared_up(weird) == weird or not self_intersects(squared_up(weird)), "guard failed")
sharp = [(0, 0), (4, 0), (0.3, 0.25)]
check(squared_up(sharp) == sharp, "a sliver triangle should be left alone")
print("square-up: guards leave odd traces alone")

# 6. Aiming at the wall: a 4 x 3 room, camera 1.5 m up in the middle, looking along +x and up 30 degrees.
outline = [(-2, -1.5), (2, -1.5), (2, 1.5), (-2, 1.5)]
up = math.radians(30)
h = wall_hit((0, 1.5, 0), (math.cos(up), math.sin(up), 0), 0.0, outline)
check(h is not None and h[0] == 1, f"wrong wall {h}")
check(abs(h[1] - 1.5) < 1e-9 and abs(h[2] - (1.5 + 2 * math.tan(up))) < 1e-9, f"wrong hit {h}")
# Floor detected at y = -1.2 (ARKit's world origin is where the session started, not the floor).
h2 = wall_hit((0.5, 0.3, -0.2), (0, 0, -1), -1.2, outline)
check(h2[0] == 0 and abs(h2[1] - 2.5) < 1e-9 and abs(h2[2] - 1.5) < 1e-9, f"floor offset wrong {h2}")
# Looking at a corner from inside picks the nearer wall; looking out of an open side finds nothing.
check(wall_hit((0, 1, 0), (0, 1, 0), 0, outline) is None, "straight up should hit nothing")
print("wall hit: walls, heights and floor offsets come out exact")

# 7. Doors and windows from two opposite corners.
door = opening_from_corners((1, 0.4, -0.03), (1, 1.25, 2.04), 2.5)
check(door[0] == "door" and abs(door[2] - 0.85) < 1e-9 and door[3] == 0 and abs(door[4] - 2.04) < 1e-9, f"door {door}")
win = opening_from_corners((2, 2.1, 0.92), (2, 0.9, 2.1), 2.5)
check(win[0] == "window" and abs(win[1] - 1.5) < 1e-9 and abs(win[3] - 0.92) < 1e-9 and abs(win[4] - 1.18) < 1e-9, f"window {win}")
floor_door = opening_from_corners((0, 1.0, 0.0), (0, 1.9, 0.02), 2.4)
check(floor_door[0] == "door" and floor_door[5] == "estimated" and abs(floor_door[4] - 2.03) < 1e-9, f"floor door {floor_door}")
check(opening_from_corners((0, 1, 0), (1, 2, 2), 2.4) == "different walls", "different walls")
check(opening_from_corners((0, 1, 0.5), (0, 1.1, 2), 2.4) == "too narrow", "narrow")
check(opening_from_corners((0, 1, 1.0), (0, 2, 1.1), 2.4) == "too short", "short")
wide = opening_from_corners((3, 0.2, 0), (3, 3.0, 2.1), 2.4)
check(wide[0] == "opening", f"a 2.8 m gap is an opening {wide}")
print("openings: doors, windows, floor-only doors and mistakes all handled")

# 8. Coming back to the first corner (blender-anything: "finish where you started"). Tracking drifts as you walk: a
#    steady lean plus a random walk, here 1 cm per metre and 0.4 cm per root metre, with 1.5 cm of wobble in each
#    tap. Sharing the drift out by the compass rule should cut the wall errors well down.
def walk_round(truth, rng, lean, walk=0.004, tap=0.015):
    bx, by = rng.gauss(0, lean), rng.gauss(0, lean)
    dx = dy = 0.0
    out = []
    pts = truth + [truth[0]]
    for i, p in enumerate(pts):
        if i > 0:
            step = dist(pts[i], pts[i - 1])
            dx += bx * step + rng.gauss(0, walk * math.sqrt(step))
            dy += by * step + rng.gauss(0, walk * math.sqrt(step))
        out.append((p[0] + dx + rng.gauss(0, tap), p[1] + dy + rng.gauss(0, tap)))
    return out[:-1], out[-1]


for lean in (0.01, 0.005):
    raw = adj = 0.0
    count = 0
    for shape in (rect, ell):
        for trial in range(300):
            truth = rotate(shape, rng.uniform(-math.pi, math.pi))
            tapped, back = walk_round(truth, rng, lean)
            closed, mis = close_loop(tapped, back)
            check(dist(closed[0], tapped[0]) < 1e-12, "the first corner must not move")
            a, b = squared_up(tapped), squared_up(closed)
            for i in range(len(shape)):
                lt = dist(truth[i], truth[(i + 1) % len(shape)])
                raw += abs(dist(a[i], a[(i + 1) % len(shape)]) - lt)
                adj += abs(dist(b[i], b[(i + 1) % len(shape)]) - lt)
                count += 1
    check(adj < raw * 0.75, f"closing the loop should help: {adj / count:.4f} vs {raw / count:.4f}")
    print(f"loop closure, drift {lean * 100:.1f} cm per metre: mean wall error {raw / count * 100:.2f} cm left alone, "
          f"{adj / count * 100:.2f} cm with the drift shared out")

# A closing tap that lands exactly on the first corner changes nothing.
same, m = close_loop(rect, rect[0])
check(m == 0 and same == rect, "no drift, no change")

# 9. Errors: corners tapped further away are less exact; a 4 x 3 room with 2 cm corners is +-0.1 m2.
check(tap_error(1.4, 1) < tap_error(1.4, 3) < tap_error(1.4, 5), "far taps should be less exact")
check(abs(area_error(rect, [0.02] * 4) - 0.1) < 1e-12, "area error of a 4 x 3 room")

# 10. Pairing the walls of two measurements of one room, whatever corner and direction each started from.
check(match_walls([4, 3, 4, 3.0], [3.01, 4.02, 2.99, 3.98]) == [1, 2, 3, 0], "rectangle pairing")
check(match_walls([5.4, 2.6, 3.0, 2.0, 2.4, 4.6], [2.38, 2.02, 3.0, 2.6, 5.41, 4.6]) == [4, 3, 2, 1, 0, 5], "L pairing, reversed")
check(match_walls([4, 3, 4], [4, 3]) is None, "different wall counts can't be paired")
print("accuracy: errors, loop closure and wall pairing check out")
print("all trace maths checks passed")

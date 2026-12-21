"""The second example clip's camera: someone standing by the bed finds a T. rex in front of the desk.
Blender coordinates (z up). pose(t) for t in 0..1 gives the camera's 4x4 world matrix as nested lists, looking down -Z."""
import math

N, FPS, W, H = 120, 24, 540, 960
F = 640.0

def smooth(a, b, t):
    t = min(1, max(0, (t - a) / (b - a)))
    return t * t * (3 - 2 * t)

def lerp(a, b, t): return [x + (y - x) * t for x, y in zip(a, b)]

def norm(v):
    l = math.sqrt(sum(x * x for x in v)); return [x / l for x in v]

def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]

def look(pos, at, roll):
    f = norm([a - p for a, p in zip(at, pos)])          # forward
    r = norm(cross(f, [0, 0, 1]))                        # right
    u = cross(r, f)                                      # up
    c, s = math.cos(roll), math.sin(roll)
    r, u = [c * x + s * y for x, y in zip(r, u)], [-s * x + c * y for x, y in zip(r, u)]
    back = [-x for x in f]
    return [[r[0], u[0], back[0], pos[0]], [r[1], u[1], back[1], pos[1]], [r[2], u[2], back[2], pos[2]], [0, 0, 0, 1]]

def pose(t):
    s = t * 5.0                                           # seconds
    k = smooth(0.0, 0.42, t)                              # the pan that finds it
    pos = lerp([-1.25, -3.45, 1.42], [-1.33, -3.36, 1.44], smooth(0.3, 1.0, t))
    pos = [pos[0] + .012 * math.sin(s * 2.1), pos[1] + .010 * math.sin(s * 1.7 + 1), pos[2] + .010 * math.sin(s * 2.9)]
    at = lerp([-3.95, -1.95, 0.85], [-3.15, -1.30, 0.95], k)
    at = [at[0] + .03 * math.sin(s * 1.3), at[1] + .03 * math.sin(s * 1.1 + 2), at[2] + .025 * math.sin(s * 1.9)]
    roll = .015 * math.sin(s * 1.6)
    return look(pos, at, roll)

# the T. rex: where it stands, which way it walks (straight at the camera's start), how far, and its height
REX_START = (-3.30, -1.15)
REX_SIZE = 1.5
REX_WALK = 0.35

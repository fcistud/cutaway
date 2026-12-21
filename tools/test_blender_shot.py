"""Check the shot export's maths: a point seen by the phone must land on the same pixel in Blender.

Builds a synthetic ARKit recording (camera circling a spot on the floor, for each way of holding the
phone), runs the app's blender_shot.py on it in real Blender, then compares pinhole projections made
with ARKit's conventions against Blender's own camera projection on many frames and points.

    tools/bpyenv/bin/python tools/test_blender_shot.py OUT_DIR
"""
import json, math, os, subprocess, sys
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
out = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "/tmp/cutaway_shot")
os.makedirs(out, exist_ok=True)
template = open(os.path.join(HERE, "..", "ios", "Cutaway", "Resources", "blender_shot.py"), encoding="utf-8").read()

W, H = 1920, 1440
K = [1452.3, 1452.3, 968.4, 712.6]          # fx, fy, cx, cy, with the principal point a little off centre


def norm(v):
    l = math.sqrt(sum(c * c for c in v)); return [c / l for c in v]


def cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def arkit_pose(pos, target, orientation):
    """ARKit camera transform (column-major) for a phone at pos looking at target, held a given way."""
    f = norm([t - p for t, p in zip(target, pos)])
    X = norm(cross(f, [0, 1, 0]))            # landscapeRight: sensor right, sensor up = world up
    Y = cross([-c for c in f], X)
    if orientation == "portrait":            # turned 90 degrees clockwise: sensor right points down
        X, Y = [-c for c in Y], X
    elif orientation == "landscapeLeft":
        X, Y = [-c for c in X], [-c for c in Y]
    elif orientation == "portraitUpsideDown":
        X, Y = Y, [-c for c in X]
    Z = [-c for c in f]
    return [*X, 0, *Y, 0, *Z, 0, *pos, 1]


def project_arkit(m, k, P, orientation):
    """Pixel (u, v) of world point P in the upright saved video, using ARKit's pinhole conventions."""
    X, Y, Z, T = [m[0:3], m[4:7], m[8:11], m[12:15]]
    d = [P[i] - T[i] for i in range(3)]
    xc, yc, zc = (sum(a * b for a, b in zip(d, ax)) for ax in (X, Y, Z))
    u = k[0] * (xc / -zc) + k[2]
    v = k[3] - k[1] * (yc / -zc)
    if orientation == "portrait":
        return H - v, u, H, W
    if orientation == "landscapeLeft":
        return W - u, H - v, W, H
    if orientation == "portraitUpsideDown":
        return v, W - u, H, W
    return u, v, W, H


points = [[0.3, 0.0, -2.2], [-0.4, 0.0, -1.8], [0.0, 0.5, -2.0], [0.2, 1.1, -2.6]]
worst = 0.0
for orientation in ("portrait", "landscapeRight", "landscapeLeft", "portraitUpsideDown"):
    frames = []
    for i in range(48):
        a = math.radians(-35 + i * 1.5)
        pos = [2.2 * math.sin(a), 1.45 + 0.05 * math.sin(i / 5), -2.0 + 2.2 * math.cos(a)]
        target = [0.1 * math.sin(i / 7), 0.15, -2.0]
        frames.append({"m": arkit_pose(pos, target, orientation), "k": K, "li": 900 + 10 * i, "lt": 5200})
    shot = {"app": "Cutaway", "version": 1, "name": f"Test {orientation}", "fps": 30, "orientation": orientation,
            "sensor": [W, H], "video": "shot.mp4", "units": "metric", "frames": frames,
            "floor": {"y": 0.0, "x": 0.0, "z": -2.0, "w": 3.0, "d": 3.0}}
    d = os.path.join(out, orientation)
    os.makedirs(d, exist_ok=True)
    vw, vh = (H, W) if "portrait" in orientation else (W, H)
    if not os.path.exists(os.path.join(d, "shot.mp4")):
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", f"testsrc=size={vw // 4}x{vh // 4}:rate=30",
                        "-frames:v", "48", "-vf", f"scale={vw}:{vh}", "-pix_fmt", "yuv420p", os.path.join(d, "shot.mp4")], check=True)
    script = template.replace("__CUTAWAY_SHOT_JSON__", json.dumps(shot).replace("'", "\\u0027"))
    path = os.path.join(d, "cutaway_shot.py")
    open(path, "w").write(script)
    before = set(bpy.data.scenes.keys())
    exec(compile(script, path, "exec"), {"__name__": "__main__", "__file__": path})
    scene = next(s for s in bpy.data.scenes if s.name not in before)
    cam = scene.camera
    assert (scene.render.resolution_x, scene.render.resolution_y) == (vw, vh)
    assert cam.data.background_images and cam.data.background_images[0].clip is not None, "video should load"
    for fi in (0, 11, 30, 47):
        scene.frame_set(fi + 1)
        for P in points:
            u, v, w, h = project_arkit(frames[fi]["m"], K, P, orientation)
            Pb = Vector((P[0], -P[2], P[1]))
            ndc = world_to_camera_view(scene, cam, Pb)
            err = math.hypot(ndc.x * w - u, (1 - ndc.y) * h - v)
            worst = max(worst, err)
            assert err < 0.5, f"{orientation} frame {fi} point {P}: off by {err:.2f} px"
    cube = next(o for o in scene.objects if o.name.startswith("Test cube"))
    assert abs(cube.location.z - 0.0) < 1e-6
    comp = getattr(scene, "compositing_node_group", None)
    print(orientation, "ok; compositor:", comp.name if comp else None)

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "shots.blend"))
print(f"BLENDER SHOT EXPORT OK (worst reprojection error {worst:.4f} px)")

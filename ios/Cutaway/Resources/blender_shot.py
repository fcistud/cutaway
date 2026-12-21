"""Cutaway shot -> Blender: your phone's camera move, matched in Blender at real scale.

How to use it
  1. Unzip the shot and keep this file next to shot.mp4.
  2. Open Blender (4.2 or newer). Go to the Scripting tab, click Open, choose this file, click Run Script.
     From a terminal you can also run:  blender -P "this file.py"
  3. Press Space to play. The camera follows your phone, your video plays behind it,
     and a test cube sits on your floor. Delete the cube and add your own things.

Rendering: press F12 (Cycles). The floor is a shadow catcher and the compositor puts your render
over the video, so what you add casts shadows onto the real floor.
The script makes a new scene, so nothing you already have is touched. Everything is in metres.

Made with Cutaway, free on the App Store. Inspired by blender-anything (MIT).
"""
import bpy, json, math, os
from mathutils import Matrix, Vector

SHOT = json.loads(r'''__CUTAWAY_SHOT_JSON__''')

# How far the saved video is turned from the camera sensor, which ARKit reports in landscape.
ROLL = {"landscapeRight": 0, "portrait": 90, "landscapeLeft": 180, "portraitUpsideDown": -90}
# ARKit is y-up; Blender is z-up. Both cameras look down their own -z with +y up.
Y_UP_TO_Z_UP = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def script_dir():
    try:
        t = bpy.context.space_data.text
        if t and t.filepath:
            return os.path.dirname(bpy.path.abspath(t.filepath))
    except Exception:
        pass
    try:
        if os.path.exists(__file__):
            return os.path.dirname(os.path.abspath(__file__))
    except Exception:
        pass
    return os.getcwd()


def camera_matrix(m, roll):
    """ARKit camera transform (16 floats, column-major) -> Blender camera world matrix."""
    M = Matrix(((m[0], m[4], m[8], m[12]), (m[1], m[5], m[9], m[13]),
                (m[2], m[6], m[10], m[14]), (m[3], m[7], m[11], m[15])))
    return Y_UP_TO_Z_UP @ M @ Matrix.Rotation(math.radians(roll), 4, "Z")


def turned_intrinsics(k, W, H, roll):
    """Focal lengths and principal point for the upright video: fx, fy, cx, cy, width, height."""
    fx, fy, cx, cy = k
    if roll == 0:
        return fx, fy, cx, cy, W, H
    if roll == 90:
        return fy, fx, H - cy, cx, H, W
    if roll == 180:
        return fx, fy, W - cx, H - cy, W, H
    return fy, fx, cy, W - cx, H, W


def kelvin_to_rgb(k):
    """Approximate colour of a light at k kelvin (Tanner Helland's fit), linear 0-1."""
    t = max(1000.0, min(40000.0, k)) / 100.0
    r = 255.0 if t <= 66 else 329.698727446 * (t - 60) ** -0.1332047592
    g = 99.4708025861 * math.log(t) - 161.1195681661 if t <= 66 else 288.1221695283 * (t - 60) ** -0.0755148492
    b = 255.0 if t >= 66 else (0.0 if t <= 19 else 138.5177312231 * math.log(t - 10) - 305.0447927307)
    lin = lambda v: (max(0.0, min(255.0, v)) / 255.0) ** 2.2
    return lin(r), lin(g), lin(b)


def composite_over_video(scene, clip):
    """Render over the video in the compositor. Blender 5 uses node groups; Blender 4 a scene tree."""
    if clip is None:
        return False
    try:
        if hasattr(scene, "compositing_node_group"):
            g = bpy.data.node_groups.new("Cutaway: render over video", "CompositorNodeTree")
            g.interface.new_socket(name="Image", in_out="OUTPUT", socket_type="NodeSocketColor")
            N, L = g.nodes, g.links
            out_socket = N.new("NodeGroupOutput").inputs[0]
            scene.compositing_node_group = g
        else:
            scene.use_nodes = True
            N, L = scene.node_tree.nodes, scene.node_tree.links
            out_socket = next(n for n in N if n.type == "COMPOSITE").inputs[0]
        rl = N.new("CompositorNodeRLayers")
        mc = N.new("CompositorNodeMovieClip")
        mc.clip = clip
        ao = N.new("CompositorNodeAlphaOver")
        images = [s for s in ao.inputs if s.type == "RGBA"]
        L.new(mc.outputs["Image"], images[0])          # background: the video
        L.new(rl.outputs["Image"], images[1])          # foreground: what you add
        L.new(ao.outputs[0], out_socket)
        return True
    except Exception as e:  # compositor APIs change between versions; the scene still works without it
        print("Cutaway: could not set up the compositor:", e)
        return False


def build():
    frames = SHOT["frames"]
    roll = ROLL.get(SHOT.get("orientation"), 0)
    W, H = SHOT["sensor"]
    fps = SHOT.get("fps", 30)
    name = SHOT.get("name") or "Shot"

    scene = bpy.data.scenes.new(f"Cutaway - {name}")
    scene.unit_settings.system = "IMPERIAL" if SHOT.get("units") == "imperial" else "METRIC"
    try:
        bpy.context.window.scene = scene
    except Exception:
        pass
    fx, fy, cx, cy, w, h = turned_intrinsics(frames[0]["k"], W, H, roll)
    scene.render.resolution_x, scene.render.resolution_y = int(round(w)), int(round(h))
    scene.render.resolution_percentage = 100
    scene.render.fps = int(round(fps))
    scene.frame_start, scene.frame_end = 1, len(frames)

    coll = bpy.data.collections.new(f"Cutaway - {name}")
    scene.collection.children.link(coll)

    # the camera, keyed on every frame
    cd = bpy.data.cameras.new("Phone camera")
    cd.sensor_fit = "HORIZONTAL"
    cd.sensor_width = 36.0
    cd.clip_start, cd.clip_end = 0.01, 500.0
    cam = bpy.data.objects.new("Phone camera", cd)
    coll.objects.link(cam)
    scene.camera = cam
    prev = None
    for i, f in enumerate(frames):
        M = camera_matrix(f["m"], roll)
        loc, rot, _ = M.decompose()
        e = rot.to_euler("XYZ", prev) if prev is not None else rot.to_euler("XYZ")
        prev = e
        cam.location, cam.rotation_euler = loc, e
        cam.keyframe_insert("location", frame=i + 1)
        cam.keyframe_insert("rotation_euler", frame=i + 1)
        fx, fy, cx, cy, w, h = turned_intrinsics(f["k"], W, H, roll)
        cd.lens = fx / w * cd.sensor_width
        cd.shift_x = (w / 2 - cx) / w           # with a horizontal sensor fit, shift is in image widths
        cd.shift_y = (cy - h / 2) / w
        for prop in ("lens", "shift_x", "shift_y"):
            cd.keyframe_insert(prop, frame=i + 1)

    # the video behind the camera
    clip = None
    path = os.path.join(script_dir(), SHOT.get("video", "shot.mp4"))
    if os.path.exists(path):
        clip = bpy.data.movieclips.load(path)
        clip.frame_start = 1
        scene.active_clip = clip
        cd.show_background_images = True
        bg = cd.background_images.new()
        bg.source = "MOVIE_CLIP"
        bg.clip = clip
        bg.alpha = 1.0
    else:
        print(f"Cutaway: put {SHOT.get('video', 'shot.mp4')} next to this script to see the video behind the camera.")

    # the floor, as a shadow catcher
    fl = SHOT.get("floor")
    if fl:
        fz, fxc, fyc = fl["y"], fl.get("x", 0.0), -fl.get("z", 0.0)
        size = max(8.0, fl.get("w", 0.0) * 2, fl.get("d", 0.0) * 2)
    else:  # no floor found: assume the phone was held about 1.4 m up
        first = camera_matrix(frames[0]["m"], roll).translation
        fz, fxc, fyc, size = first.z - 1.4, first.x, first.y, 8.0
    me = bpy.data.meshes.new("Floor (shadow catcher)")
    s = size / 2
    me.from_pydata([(fxc - s, fyc - s, fz), (fxc + s, fyc - s, fz), (fxc + s, fyc + s, fz), (fxc - s, fyc + s, fz)], [], [(0, 1, 2, 3)])
    floor = bpy.data.objects.new("Floor (shadow catcher)", me)
    coll.objects.link(floor)
    floor.is_shadow_catcher = True
    floor["evidence"] = "measured" if fl else "guessed"
    floor["basis"] = "floor plane found by the phone" if fl else "no floor found; assumed 1.4 m below the phone"

    # a test cube where the first frame looks at the floor
    M0 = camera_matrix(frames[0]["m"], roll)
    pos, fwd = M0.translation, (M0.to_3x3() @ Vector((0, 0, -1))).normalized()
    t = (fz - pos.z) / fwd.z if fwd.z < -0.05 else -1
    spot = pos + fwd * t if 0.2 < t < 8 else Vector((pos.x + fwd.x * 1.5, pos.y + fwd.y * 1.5, fz))
    cm = bpy.data.meshes.new("Test cube")
    q = 0.15
    cm.from_pydata([(x, y, z) for z in (0, 2 * q) for x, y in ((-q, -q), (q, -q), (q, q), (-q, q))], [],
                   [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    mat = bpy.data.materials.new("Cutaway test cube")
    mat.diffuse_color = (1.0, 0.56, 0.02, 1)
    try:
        mat.use_nodes = True
        b = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value = (1.0, 0.56, 0.02, 1)
    except Exception:
        pass
    cm.materials.append(mat)
    cube = bpy.data.objects.new("Test cube (delete me)", cm)
    cube.location = (spot.x, spot.y, fz)
    coll.objects.link(cube)

    # light: a soft sun from above, and a world that follows the phone's light estimate
    sd = bpy.data.lights.new("Soft sun", "SUN")
    sd.energy, sd.angle = 2.0, math.radians(25)
    sun = bpy.data.objects.new("Soft sun", sd)
    sun.rotation_euler = (math.radians(20), 0.0, math.radians(30))
    coll.objects.link(sun)
    world = bpy.data.worlds.new(f"Cutaway light - {name}")
    scene.world = world
    try:
        world.use_nodes = True
        bgn = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
        li = [f.get("li") or 1000.0 for f in frames]
        lt = [f.get("lt") or 6500.0 for f in frames]
        step = 5
        for i in range(0, len(frames), step):
            a, z = max(0, i - 15), min(len(frames), i + 16)
            strength = max(0.2, min(3.0, sum(li[a:z]) / (z - a) / 1000.0))
            bgn.inputs[0].default_value = (*kelvin_to_rgb(sum(lt[a:z]) / (z - a)), 1)
            bgn.inputs[1].default_value = strength
            bgn.inputs[0].keyframe_insert("default_value", frame=i + 1)
            bgn.inputs[1].keyframe_insert("default_value", frame=i + 1)
    except Exception as e:
        print("Cutaway: could not animate the world light:", e)

    # render settings for compositing over the video
    scene.render.engine = "CYCLES"
    try:
        scene.cycles.samples = 64
        scene.cycles.use_denoising = True
    except Exception:
        pass
    scene.render.film_transparent = True
    try:
        scene.view_settings.view_transform = "Standard"   # leaves the phone's video colours as they are
    except Exception:
        pass
    composited = composite_over_video(scene, clip)
    scene.frame_set(1)
    print(f"Cutaway: '{name}' ready: {len(frames)} frames at {fps} fps, {w:.0f} x {h:.0f}"
          f"{', composited over the video' if composited else ''}. Press Space to play.")
    return scene


build()

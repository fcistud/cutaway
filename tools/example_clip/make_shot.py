"""Turns the rendered example frames into the app's example shot: shot.mp4 and camera.json, in Cutaway's own format.
Blender's z-up numbers become y-up (x, z, -y); the camera keeps looking down its own -z with +y up."""
import json, glob, os, subprocess, sys
out = sys.argv[1]
src = os.environ.get('SRC', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out'))
parts = [sys.argv[2]] if len(sys.argv) > 2 else sorted(glob.glob(src + '/cameras_*.json'))
cams, meta = {}, None
for p in parts:
    j = json.load(open(p)); meta = meta or j
    cams.update({int(k): v for k, v in j['cameras'].items()})
n = 0
while os.path.exists(f'{src}/frames/f_{n:04d}.jpg') and n in cams: n += 1      # the frames rendered so far, in order
W, H = meta['size']; F = meta['focal']; fps = meta['fps']
C = [[1, 0, 0, 0], [0, 0, 1, 0], [0, -1, 0, 0], [0, 0, 0, 1]]
def mul(a, b): return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]
frames = []
for i in range(n):
    m = mul(C, cams[i])                                  # rows
    col = [m[r][c] for c in range(4) for r in range(4)]  # column-major, as ARKit's simd matrices are stored
    frames.append({'t': round(i / fps, 4), 'm': [round(v, 6) for v in col], 'k': [F, F, W / 2, H / 2], 'li': 950, 'lt': 3600})
os.makedirs(out, exist_ok=True)
info = {'app': 'Cutaway', 'version': 2, 'name': 'Example clip', 'fps': fps, 'orientation': 'upright', 'size': [W, H],
        'video': 'shot.mp4', 'frames': frames, 'floor': {'y': 0.0}, 'room': meta['room'], 'things': meta['things'],
        'credit': "blender-anything's made-up night room (github.com/TiElixir/blender-anything, MIT): filmed in Blender, so every camera is exact"}
json.dump(info, open(os.path.join(out, 'camera.json'), 'w'), separators=(',', ':'))
subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', str(fps), '-i', src + '/frames/f_%04d.jpg', '-frames:v', str(n),
                '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
                os.path.join(out, 'shot.mp4')], check=True)
print('wrote', out, n, 'frames')

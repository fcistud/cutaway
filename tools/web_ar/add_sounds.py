"""Gives the web's AR creatures their voices, in time with their performances.

    python3 -I tools/web_ar/add_sounds.py docs/ar/files      (needs usd-core and ffmpeg)

Each .usdz gets the sound inside it (AR Quick Look plays it from where the creature stands). The same track is saved
next to it as an .mp3, for Android's Scene Viewer and for the page itself. Uses the app's own sounds (all CC0).
"""
import json, os, shutil, subprocess, sys, tempfile, zipfile
from pxr import Sdf, Usd, UsdGeom, UsdMedia, UsdUtils

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.abspath(os.path.join(HERE, '..', '..', 'ios', 'Cutaway', 'Resources'))
ITEMS = {i['id']: i for i in json.load(open(os.path.join(APP, 'Library', 'library.json')))['items']}
SOUNDS = json.load(open(os.path.join(APP, 'Sounds', 'sounds.json')))['sounds']


def track(voice, at, seconds, out):
    """The voice at `at` seconds in an otherwise silent track, as long as the performance so that both go round together."""
    v = SOUNDS[voice]
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', os.path.join(APP, 'Sounds', v['file']), '-af',
                    f"volume={v['gain']},adelay={int(at * 1000)}:all=1,apad,atrim=0:{seconds},afade=t=out:st={max(0, seconds - 0.25)}:d=0.25",
                    '-ac', '1', '-ar', '44100', '-b:a', '56k', out], check=True)


def put_in(usdz, m4a):
    d = tempfile.mkdtemp()
    try:
        with zipfile.ZipFile(usdz) as z: z.extractall(d); root = z.namelist()[0]
        if os.path.exists(os.path.join(d, 'voice.m4a')): os.remove(os.path.join(d, 'voice.m4a'))
        shutil.copy(m4a, os.path.join(d, 'voice.m4a'))
        stage = Usd.Stage.Open(os.path.join(d, root))
        top = stage.GetDefaultPrim() or next(iter(stage.GetPseudoRoot().GetChildren()))
        path = top.GetPath().AppendChild('Voice')
        if stage.GetPrimAtPath(path): stage.RemovePrim(path)
        a = UsdMedia.SpatialAudio.Define(stage, path)
        a.CreateFilePathAttr(Sdf.AssetPath('voice.m4a'))
        a.CreateAuralModeAttr(UsdMedia.Tokens.spatial)
        a.CreatePlaybackModeAttr(UsdMedia.Tokens.loopFromStage)
        a.CreateGainAttr(1.0)
        stage.GetRootLayer().Save()
        del stage
        made = os.path.join(d, 'made.usdz')
        if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(os.path.join(d, root)), made): raise SystemExit('could not pack ' + usdz)
        shutil.copy(made, usdz)
    finally: shutil.rmtree(d)


def main():
    folder = sys.argv[1]
    times = json.load(open(os.path.join(folder, 'times.json')))
    total = 0
    for name, t in sorted(times.items()):
        id = name.removesuffix('-real')
        voice = ITEMS[id].get('voice')
        if not voice or t['speaks'] is None: print(f'{name:22s} silent'); continue
        with tempfile.TemporaryDirectory() as d:
            m4a = os.path.join(d, 'v.m4a'); track(voice, t['speaks'], t['seconds'], m4a)
            put_in(os.path.join(folder, name + '.usdz'), m4a)
        if name == id:
            mp3 = os.path.join(folder, id + '.mp3'); track(voice, t['speaks'], t['seconds'], mp3); total += os.path.getsize(mp3)
        print(f"{name:22s} {voice:10s} at {t['speaks']:.2f} of {t['seconds']:.1f} s")
    print(total // 1024, 'KB of mp3')


if __name__ == '__main__': main()

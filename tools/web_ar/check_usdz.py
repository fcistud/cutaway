"""Checks .usdz files with USD's own validators, plus what AR Quick Look needs: y up, metres, a skeleton that moves."""
import glob, os, sys, zipfile
from pxr import Usd, UsdGeom, UsdSkel, UsdShade, UsdValidation

SKIP = ('usdPhysics', 'usdLux', 'usdMedia')
bad = 0
for f in sorted(p for a in sys.argv[1:] for p in (glob.glob(os.path.join(a, '*.usdz')) if os.path.isdir(a) else [a])):
    s = Usd.Stage.Open(f)
    reg = UsdValidation.ValidationRegistry()
    names = [m.name for m in reg.GetAllValidatorMetadata() if not m.name.startswith(SKIP)]
    ctx = UsdValidation.ValidationContext(reg.GetOrLoadValidatorsByName(names))
    errors = [e for e in ctx.Validate(s)]
    said = sorted({f'{e.GetValidator().name if e.GetValidator() else ""}: {e.GetMessage()[:150]}' for e in errors})
    up, unit = UsdGeom.GetStageUpAxis(s), UsdGeom.GetStageMetersPerUnit(s)
    skel = [p for p in s.Traverse() if p.IsA(UsdSkel.Animation)]
    moving = any(UsdSkel.Animation(p).GetRotationsAttr().GetNumTimeSamples() > 2 for p in skel)
    z = zipfile.ZipFile(f)
    stored = all(i.compress_type == zipfile.ZIP_STORED for i in z.infolist())
    aligned = all((i.header_offset + 30 + len(i.filename.encode()) + int.from_bytes(open(f, 'rb').read()[i.header_offset + 28:i.header_offset + 30], 'little')) % 64 == 0 for i in z.infolist())
    # the shape as it's drawn: skinned, at the first frame
    flat = Usd.Stage.Open(s.Flatten())
    UsdSkel.BakeSkinning(flat.Traverse())
    lo, hi = [1e9] * 3, [-1e9] * 3
    for p in flat.Traverse():
        if not p.IsA(UsdGeom.Mesh): continue
        m = UsdGeom.Xformable(p).ComputeLocalToWorldTransform(Usd.TimeCode(1))
        for v in UsdGeom.Mesh(p).GetPointsAttr().Get(Usd.TimeCode(1)):
            w = m.Transform(v); lo = [min(a, c) for a, c in zip(lo, w)]; hi = [max(a, c) for a, c in zip(hi, w)]
    ok = up == 'Y' and abs(unit - 1) < 1e-6 and stored and aligned and lo[1] > -0.03
    size = [a - c for a, c in zip(hi, lo)]
    print(f"{os.path.basename(f):24s} {'ok ' if ok else 'BAD'} {size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m, lowest {lo[1]:.2f}, {'moves' if moving else 'still'}, {len(errors)} notes")
    for e in said[:3]: print('      ', e)
    bad += not ok
sys.exit(1 if bad else 0)

"""Builds Cutaway's sounds: animal calls, footsteps, effects and three short tunes, plus sounds.json.
Short sounds are .m4a; the ones that repeat are .flac, which has no gap at the join.

    CUTAWAY_SOURCES=~/sources python3 tools/sounds/build_sounds.py          (needs numpy, scipy and ffmpeg)

CUTAWAY_SOURCES is a folder with both of the collections below cloned into it.

Recordings are CC0 (public domain): from github.com/AntumMT/mod-sounds, only the files its sources.md marks CC0, and
Kenney's packs through github.com/ETdoFresh/kenney.nl. The dinosaurs' voices are those recordings slowed down and
layered. The tunes, the bubbles, the wind and the beeps are made here from scratch, so nothing in a shared video
belongs to anyone else.
"""
import json, os, re, subprocess, sys
import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt, resample_poly

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '..', 'ios', 'Cutaway', 'Resources', 'Sounds')
SOURCES = os.path.expanduser(os.environ.get('CUTAWAY_SOURCES', os.path.join(HERE, '..', '..', '..', 'ext-sounds')))
SOUNDS = os.path.join(SOURCES, 'mod-sounds')          # github.com/AntumMT/mod-sounds
KENNEY = os.path.join(SOURCES, 'kenney.nl')           # github.com/ETdoFresh/kenney.nl
SR = 44100
rng = np.random.default_rng(7)
credits = set()


def cc0_names():
    """The sound names sources.md lists as CC0."""
    names = {}
    for line in open(os.path.join(SOUNDS, 'sources.md'), encoding='utf-8'):
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if len(cells) < 3 or cells[2] != 'CC0': continue
        m = re.match(r'\[(.+?)\]\s*(?:\[|\(|$)', cells[0])
        if m: names[m.group(1)] = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', cells[1])
    return names


CC0 = cc0_names()


def allowed(name):
    for pattern, by in CC0.items():
        rx = re.escape(pattern).replace(r'\*', '.*')
        rx = re.sub(r'\\\[(\d)\\?-(\d)\\\]', r'[\1-\2]', rx)
        if re.fullmatch(rx, name): return by
    return None


def read(path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-ac', '1', '-ar', str(SR), '-f', 'f32le', '-'], capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).astype(np.float64)


def rec(name):
    by = allowed(name)
    assert by, f'{name} is not marked CC0'
    credits.add(f'{name.replace("_", " ")}: {by}')
    return trim(read(os.path.join(SOUNDS, 'sounds', f'sounds_{name}.ogg')))


def ken(pack, name):
    for root, _, files in os.walk(os.path.join(KENNEY, pack)):
        if name + '.ogg' in files: return trim(read(os.path.join(root, name + '.ogg')))
    raise FileNotFoundError(name)


def trim(x, floor=0.004):
    loud = np.flatnonzero(np.abs(x) > floor * np.max(np.abs(x) + 1e-9) * 4)
    return x[max(0, loud[0] - 200):loud[-1] + 2000] if len(loud) else x


def pitch(x, k):
    """Plays it k times as fast: k < 1 is lower and longer."""
    up, down = 200, max(1, int(round(200 * k)))
    return resample_poly(x, up, down)


def band(x, lo=None, hi=None, order=3):
    if lo and hi: sos = butter(order, [lo, hi], 'band', fs=SR, output='sos')
    elif lo: sos = butter(order, lo, 'high', fs=SR, output='sos')
    else: sos = butter(order, hi, 'low', fs=SR, output='sos')
    return sosfilt(sos, x)


def mix(*parts, length=None):
    """(signal, gain, start seconds) → one signal."""
    n = max(int(s * SR) + len(x) for x, g, s in parts)
    if length: n = int(length * SR)
    y = np.zeros(n)
    for x, g, s in parts:
        a = int(s * SR); b = min(n, a + len(x))
        if b > a: y[a:b] += g * x[:b - a]
    return y


def fade(x, a=0.004, r=0.05):
    x = x.copy(); na, nr = max(1, int(a * SR)), max(1, int(r * SR))
    na, nr = min(na, len(x)), min(nr, len(x))
    x[:na] *= np.linspace(0, 1, na); x[-nr:] *= np.linspace(1, 0, nr) ** 1.5
    return x


def room(x, seconds=0.5, wet=0.22, dark=2600):
    n = int(seconds * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (n / 6.0)); ir = band(ir, 120, dark); ir /= np.sqrt(np.sum(ir ** 2))
    y = fftconvolve(np.concatenate([x, np.zeros(n)]), ir)[:len(x) + n]
    return np.concatenate([x, np.zeros(n)]) + wet * y


def drive(x, k=2.0): return np.tanh(k * x / (np.max(np.abs(x)) + 1e-9)) / np.tanh(k)
def norm(x, peak=0.9): return x * peak / (np.max(np.abs(x)) + 1e-9)
def t_(seconds): return np.arange(int(seconds * SR)) / SR
def noise(seconds): return rng.standard_normal(int(seconds * SR))


# ---------------------------------------------------------------- animals

def roar():
    lion, tiger, eleph, gorilla = rec('lion_bellow'), rec('tiger_snarl_04'), rec('elephant_trumpet'), rec('gorilla_roar')
    a = norm(pitch(lion, 0.60)); b = norm(pitch(tiger, 0.52)); c = norm(band(pitch(eleph, 0.46), 180, 2600)); d = norm(pitch(gorilla, 0.55))
    T = 2.5
    env = np.interp(t_(T), [0, 0.06, 0.5, 1.5, T], [0, 1, 1, 0.75, 0])
    rumble = band(noise(T), 34, 95) * env; rumble = norm(rumble)
    y = mix((a, 0.9, 0.02), (b, 0.75, 0.0), (c, 0.42, 0.12), (d, 0.5, 0.05), (rumble, 0.5, 0), length=T)
    y = drive(y, 2.2) * np.interp(t_(T), [0, 0.03, 1.9, T], [0, 1, 0.85, 0])
    return room(y, 0.6, 0.25)


def screech():
    a = norm(pitch(rec('peacock_02'), 1.18))[:int(0.9 * SR)]; b = norm(pitch(rec('tiger_snarl_02'), 1.55))[:int(1.0 * SR)]; c = norm(pitch(rec('vulture'), 0.9))
    y = mix((a, 0.55, 0.03), (b, 0.7, 0), (c, 0.45, 0.08), length=1.05)
    return room(fade(drive(y, 2.0), 0.005, 0.25), 0.3, 0.18, 4000)


def bellow():
    a = norm(pitch(rec('cow_moo_02'), 0.55)); b = norm(pitch(rec('bear_01'), 0.6)); T = 2.4
    y = mix((a, 0.9, 0), (b, 0.45, 0.1), length=T)
    return room(fade(drive(y, 1.7), 0.02, 0.6), 0.5, 0.2)


def longcall():
    a = norm(band(pitch(rec('elephant_trumpet'), 0.42), 70, 2200)); b = norm(pitch(rec('cow_moo_01'), 0.42)); T = 3.0
    y = mix((a, 0.7, 0.1), (b, 0.8, 0), length=T)
    return room(fade(y, 0.05, 0.9), 0.9, 0.35, 1800)


def cut(x, seconds, r=0.12): return fade(x[:int(seconds * SR)], 0.004, r)


def bee_loop(f=1.0):
    x = pitch(rec('bee'), f); return loopable(x, 2.0)


def whale():
    T = 3.2; t = t_(T)
    f = np.interp(t, [0, 0.7, 1.4, 2.4, T], [150, 230, 175, 290, 120]); ph = 2 * np.pi * np.cumsum(f) / SR
    vib = 1 + 0.02 * np.sin(2 * np.pi * 5 * t)
    y = np.sin(ph * vib[0]) + 0.45 * np.sin(2 * ph) + 0.2 * np.sin(3 * ph + 0.5)
    y *= np.interp(t, [0, 0.25, 1.1, 1.5, 2.2, T], [0, 1, 0.8, 0.45, 1, 0]) * (1 + 0.12 * np.sin(2 * np.pi * 6.3 * t))
    return room(y, 1.4, 0.6, 1500)


def dolphin():
    y = []
    for k in range(9): y.append((np.sin(2 * np.pi * 2600 * t_(0.012)) * np.hanning(int(0.012 * SR)), 0.55, 0.02 + k * (0.05 - k * 0.0025)))
    for s, a, b in [(0.45, 5200, 8200), (0.72, 8800, 5600)]:
        t = t_(0.22); f = np.interp(t, [0, 0.11, 0.22], [a, b, a * 0.95]); y.append((np.sin(2 * np.pi * np.cumsum(f) / SR) * np.hanning(len(t)), 0.6, s))
    return room(mix(*y, length=1.05), 0.35, 0.3, 9000)


def bubbles(T=1.3, n=16, lo=350, hi=900):
    parts = []
    for i in range(n):
        d = rng.uniform(0.04, 0.10); t = t_(d); f0 = rng.uniform(lo, hi)
        f = f0 * (1 + 1.3 * (t / d) ** 2); parts.append((np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 22) * (1 - np.exp(-t * 900)), rng.uniform(0.3, 1), rng.uniform(0, T - 0.12)))
    return fade(mix(*parts, length=T), 0.004, 0.15)


def skitter():
    parts = []
    for i in range(26): parts.append((pitch(ken('kenney_impactsounds', f'impactWood_light_00{i % 5}'), rng.uniform(2.0, 2.8))[:2600], rng.uniform(0.35, 1), i * 0.036 + rng.uniform(0, 0.012)))
    return fade(band(mix(*parts, length=1.05), 900), 0.002, 0.15)


def clack():
    parts = [(pitch(ken('kenney_impactsounds', f'impactWood_medium_00{i}'), 1.7)[:6000], 0.9, s) for i, s in [(0, 0), (1, 0.12), (2, 0.24), (0, 0.48)]]
    return fade(mix(*parts, length=0.75), 0.002, 0.1)


def radio():
    def beep(f, d): t = t_(d); return np.sin(2 * np.pi * f * t) * np.minimum(1, np.minimum(t, d - t) * 400)
    hiss = band(noise(0.9), 1200, 3400) * 0.05
    return mix((beep(880, 0.09), 0.5, 0), (beep(1320, 0.12), 0.5, 0.12), (hiss, 1, 0.02), (beep(880, 0.07), 0.35, 0.62), length=0.95)


def robot():
    a = norm(rec('robot_02')); t = t_(0.5); f = np.interp(t, [0, 0.2, 0.5], [180, 420, 240])
    servo = np.sign(np.sin(2 * np.pi * np.cumsum(f) / SR)) * 0.25 * np.hanning(len(t)); servo = band(servo, 200, 2800)
    return fade(mix((a, 0.9, 0), (servo, 0.6, 0.35), length=1.0), 0.004, 0.12)


# ---------------------------------------------------------------- footsteps and effects

def thud(k=1.0, d=0.55):
    t = t_(d); f = 38 + 45 * np.exp(-t * 26); body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)
    hit = norm(pitch(ken('kenney_impactsounds', 'impactSoft_heavy_001'), 0.6 * k)); dust = band(noise(d), 60, 420) * np.exp(-t * 14)
    return room(fade(drive(mix((body, 1.0, 0), (hit, 0.6, 0), (norm(dust), 0.3, 0.005), length=d), 1.6), 0.001, 0.2), 0.35, 0.16, 900)


def drop():
    a = norm(pitch(ken('kenney_impactsounds', 'impactSoft_medium_002'), 0.8)); t = t_(0.18)
    bo = np.sin(2 * np.pi * (120 * t + 160 * t ** 2)) * np.exp(-t * 18)
    return fade(mix((a, 0.8, 0), (bo, 0.7, 0), length=0.4), 0.001, 0.12)


def pop():
    t = t_(0.09); f = np.interp(t, [0, 0.09], [420, 1150]); return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 26) * (1 - np.exp(-t * 1500))


def tick():
    t = t_(0.03); return (np.sin(2 * np.pi * 2400 * t) * 0.6 + band(noise(0.03), 3000) * 0.4) * np.exp(-t * 220)


def shutter():
    a = band(noise(0.05), 1800, 9000) * np.exp(-t_(0.05) * 90); b = band(noise(0.06), 900, 6000) * np.exp(-t_(0.06) * 70)
    return mix((a, 1, 0), (b, 0.8, 0.07), length=0.2)


def boing():
    t = t_(0.6); f = 170 * (1 + 0.55 * np.exp(-t * 5) * np.sin(2 * np.pi * 9 * t)) + 90 * t
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 5) + 0.25 * np.sin(4 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7)


def whoosh():
    t = t_(0.5); env = np.sin(np.pi * t / 0.5) ** 2; x = noise(0.5); lo = band(x, 200, 900); hi = band(x, 900, 3800); m = t / 0.5
    return (lo * (1 - m) + hi * m) * env


def splash():
    t = t_(0.9); return fade(band(noise(0.9), 500, 7000) * np.exp(-t * 6) * (1 - np.exp(-t * 120)) + 0.8 * np.concatenate([bubbles(0.9, 14)]), 0.002, 0.2)


# ---------------------------------------------------------------- loops

def loopable(x, seconds):
    """Joins the end to the beginning with a cross-fade, so it can repeat without a click."""
    n, f = int(seconds * SR), int(0.25 * SR)
    while len(x) < n + f: x = np.concatenate([x[:-f], x[-f:] * np.linspace(1, 0, f) + x[:f] * np.linspace(0, 1, f), x[f:]])
    y = x[:n].copy(); y[:f] = y[:f] * np.sqrt(np.linspace(0, 1, f)) + x[n:n + f] * np.sqrt(np.linspace(1, 0, f))
    return y


def wrap(total, parts):
    """Adds each part at its time, letting tails run over the end back to the beginning."""
    n = int(round(total * SR)); y = np.zeros(n)
    for x, g, s in parts:
        i = (int(round(s * SR)) + np.arange(len(x))) % n
        np.add.at(y, i, g * x)
    return y


def hz(note): return 440 * 2 ** ((note - 69) / 12)


def kick(d=0.32):
    t = t_(d); return np.sin(2 * np.pi * np.cumsum(46 + 120 * np.exp(-t * 32)) / SR) * np.exp(-t * 8) * (1 - np.exp(-t * 2000))


def clap():
    x = np.zeros(int(0.22 * SR))
    for s in (0, 0.011, 0.022): i = int(s * SR); x[i:] += noise(0.22)[:len(x) - i] * np.exp(-t_(0.22)[:len(x) - i] * (120 if s < 0.02 else 22))
    return band(x, 900, 5200)


def hat(d=0.05): return band(noise(d), 7000) * np.exp(-t_(d) * (90 if d < 0.1 else 18))


def saw(f, d, detune=0.0):
    t = t_(d); y = np.zeros(len(t))
    for k in range(1, int(9000 / f)): y += np.sin(2 * np.pi * f * (1 + detune) * k * t) / k
    return y


def pluck_bass(f, d):
    return band(saw(f, d), None, 700) * np.exp(-t_(d) * 7) * np.minimum(1, t_(d) * 400)


def stab(notes, d=0.22):
    y = sum(saw(hz(n), d, det) for n in notes for det in (-0.004, 0.004)); return band(y, 250, 3200) * np.exp(-t_(d) * 13) * np.minimum(1, t_(d) * 500)


def pan_note(f, d=0.6):
    """A steel-pan-like note: a few inharmonic partials that die at different speeds."""
    t = t_(d); return (np.sin(2 * np.pi * f * t) * np.exp(-t * 6) + 0.5 * np.sin(2 * np.pi * 2.0 * f * t + 1.2 * np.sin(2 * np.pi * f * t) * np.exp(-t * 9)) * np.exp(-t * 10)
                       + 0.2 * np.sin(2 * np.pi * 3.01 * f * t) * np.exp(-t * 16)) * np.minimum(1, t * 900)


def bell(f, d=1.4):
    t = t_(d); return (np.sin(2 * np.pi * f * t) * np.exp(-t * 3.2) + 0.35 * np.sin(2 * np.pi * 2.76 * f * t) * np.exp(-t * 6) + 0.16 * np.sin(2 * np.pi * 5.4 * f * t) * np.exp(-t * 11)) * np.minimum(1, t * 1200)


def disco():
    """Four bars at 120: kick, clap, hats, octave bass and off-beat chords."""
    beat = 0.5; total = 16 * beat; p = []
    chords = [([57, 60, 64, 67], 33), ([53, 57, 60, 64], 29), ([55, 59, 62, 65], 31), ([52, 56, 59, 62], 28)]
    for b in range(16):
        p.append((kick(), 1.0, b * beat))
        if b % 2 == 1: p.append((clap(), 0.35, b * beat))
        p.append((hat(0.14), 0.16, (b + 0.5) * beat))
        for q in (0.25, 0.75): p.append((hat(), 0.08, (b + q) * beat))
        notes, root = chords[b // 4]
        p.append((pluck_bass(hz(root), 0.24), 0.42, b * beat)); p.append((pluck_bass(hz(root + 12), 0.2), 0.36, (b + 0.5) * beat))
        p.append((stab([n + 12 for n in notes]), 0.05, (b + 0.5) * beat))
        if b % 4 == 3: p.append((stab([n + 12 for n in notes]), 0.045, (b + 0.75) * beat))
    return drive(wrap(total, p), 1.4), total


def calypso():
    """Four bars at 112: steel-pan tune, shaker, claves and bass. A tune of its own."""
    beat = 60 / 112; total = 16 * beat; p = []
    tune = [(0, 72), (0.75, 76), (1.5, 79), (2, 81), (2.75, 79), (3.5, 76), (4, 77), (4.75, 74), (5.5, 77), (6, 79), (6.5, 77), (7, 74),
            (8, 72), (8.75, 76), (9.5, 79), (10, 84), (10.75, 81), (11.5, 79), (12, 77), (12.5, 76), (13, 74), (13.75, 71), (14.5, 74), (15, 72)]
    for s, n in tune: p.append((pan_note(hz(n)), 0.34, s * beat)); p.append((pan_note(hz(n - 5 if n % 12 in (0, 5, 7) else n - 4)), 0.14, s * beat))
    roots = [36, 41, 36, 43]
    for bar in range(4):
        for s, o in [(0, 0), (1.5, 7), (2, 12), (3, 7)]: p.append((pluck_bass(hz(roots[bar] + o), 0.32), 0.5, (bar * 4 + s) * beat))
        for s in (0, 0.75, 1.5, 2.5, 3): p.append((np.sin(2 * np.pi * 2500 * t_(0.05)) * np.exp(-t_(0.05) * 90), 0.10, (bar * 4 + s) * beat))
        for s in np.arange(0, 4, 0.5): p.append((hat(0.05), 0.11 if s % 1 else 0.07, (bar * 4 + s) * beat))
        for s in (0, 2): p.append((kick(), 0.7, (bar * 4 + s) * beat))
    return drive(wrap(total, p), 1.3), total


def winter():
    """Four slow bars of bells over a soft drone."""
    beat = 60 / 84; total = 16 * beat; p = []
    for s, n in [(0, 76), (1, 79), (2, 83), (3, 79), (4, 74), (5, 78), (6, 81), (7, 78), (8, 72), (9, 76), (10, 79), (11, 84), (12, 74), (13, 78), (14, 81), (15, 86)]:
        p.append((bell(hz(n)), 0.3, s * beat))
    for bar, r in enumerate([52, 50, 48, 50]):
        d = 4 * beat + 0.6; t = t_(d); e = np.minimum(1, np.minimum(t / 0.6, (d - t) / 0.6))
        for o in (0, 7, 12): p.append((np.sin(2 * np.pi * hz(r + o) * t) * e, 0.10, bar * 4 * beat))
        for s in range(8): p.append((band(noise(0.06), 5200, 9500) * np.exp(-t_(0.06) * 55), 0.05, (bar * 4 + s / 2) * beat))
    return wrap(total, p), total


def underwater():
    T = 6.0; n = int(T * SR); x = loopable(band(noise(T + 1), 40, 380), T); t = np.arange(n) / SR
    x = norm(x) * (0.8 + 0.2 * np.sin(2 * np.pi * t / T * 2)); b = wrap(T, [(bubbles(1.3, 10, 260, 700), 0.35, 0.8), (bubbles(1.0, 7, 300, 800), 0.28, 3.6)])
    return x * 0.6 + b, T


def wind():
    T = 6.0; n = int(T * SR); t = np.arange(n) / SR; x = noise(T + 1)
    a, b = norm(loopable(band(x, 180, 520), T)), norm(loopable(band(x, 500, 1100), T)); m = 0.5 + 0.5 * np.sin(2 * np.pi * t / T)
    return a * (0.55 + 0.3 * m) + b * 0.35 * (1 - m), T


def jungle():
    T = 6.0; c = norm(loopable(rec('cicada_03'), T)); birds = [norm(rec('bird_01')), norm(rec('bird_02'))]
    return c * 0.28 + wrap(T, [(birds[0][:int(1.6 * SR)], 0.5, 0.7), (birds[1][:int(1.6 * SR)], 0.4, 3.4)]), T


def farm():
    T = 8.0; return norm(loopable(rec('cricket'), T)) * 0.12 + wrap(T, [(norm(rec('bird_03'))[:int(1.6 * SR)], 0.4, 1.2), (norm(rec('rooster')), 0.3, 4.4)]), T


BANK = {
    # voices
    'roar': (roar, 1.0), 'screech': (screech, 0.8), 'bellow': (bellow, 0.9), 'longcall': (longcall, 0.85),
    'moo': (lambda: rec('cow_moo_02'), 0.8), 'neigh': (lambda: rec('horse_neigh_02'), 0.75), 'snort': (lambda: cut(rec('horse_snort_01'), 1.2), 0.6),
    'bray': (lambda: cut(rec('camel_01'), 1.9, 0.3), 0.6), 'bleat': (lambda: rec('lamb'), 0.6), 'bark': (lambda: rec('dog_bark'), 0.8),
    'yip': (lambda: cut(rec('puppy_bark'), 1.0), 0.7), 'howl': (lambda: cut(rec('wolf_howl'), 3.4, 0.6), 0.75), 'croak': (lambda: rec('frog'), 0.8),
    'hiss': (lambda: rec('cobra_01'), 0.8), 'squeak': (lambda: rec('mouse'), 0.6), 'buzz': (lambda: cut(rec('bee'), 1.3, 0.3), 0.6),
    'skitter': (skitter, 0.7), 'clack': (clack, 0.7), 'whale': (whale, 0.8), 'dolphin': (dolphin, 0.55), 'bubbles': (bubbles, 0.6),
    'robot': (robot, 0.6), 'radio': (radio, 0.5), 'growl': (lambda: cut(pitch(rec('bear_02'), 0.8), 1.4, 0.3), 0.8), 'bones': (lambda: rec('skeleton_bones'), 0.7),
    # feet
    'step-huge': (thud, 1.0), 'step-hoof': (lambda: cut(pitch(ken('kenney_impactsounds', 'impactWood_medium_003'), 0.9), 0.18), 0.35),
    'step-paw': (lambda: cut(ken('kenney_impactsounds', 'footstep_carpet_002'), 0.22), 0.25), 'step-boot': (lambda: cut(ken('kenney_impactsounds', 'footstep_concrete_001'), 0.25), 0.35),
    'step-metal': (lambda: cut(pitch(ken('kenney_impactsounds', 'impactMetal_light_002'), 0.7), 0.25), 0.4),
    # effects
    'drop': (drop, 0.7), 'drop-huge': (lambda: thud(0.8, 0.7), 1.0), 'pop': (pop, 0.5), 'tick': (tick, 0.25), 'shutter': (shutter, 0.5), 'boing': (boing, 0.6),
    'whoosh': (whoosh, 0.6), 'splash': (splash, 0.6), 'inflate': (lambda: rec('balloon_inflate'), 0.6), 'squeaky': (lambda: rec('toy_squeak_01'), 0.5),
    'stand-up': (lambda: cut(ken('kenney_rpgaudio', 'bookPlace1'), 0.4), 0.7), 'done': (lambda: ken('kenney_musicjingles', 'jingles_PIZZI10'), 0.6),
}
LOOPS = {'music-disco': (disco, 0.75), 'music-calypso': (calypso, 0.75), 'music-winter': (winter, 0.6), 'air-underwater': (underwater, 0.5), 'air-wind': (wind, 0.4),
         'air-jungle': (jungle, 0.4), 'air-farm': (farm, 0.4)}


def save(name, x, peak, loop=False):
    x = norm(np.asarray(x, dtype=np.float64) - np.mean(x), 0.89)
    rate = SR
    if loop:
        file = name + '.flac'
        if name.startswith('air-'):                    # rumble and birdsong: half the rate is plenty
            y = np.concatenate([x[-SR:], x, x[:SR]]); y = resample_poly(y, 1, 2); x = y[SR // 2:SR // 2 + len(x) // 2]; rate = SR // 2
        codec = ['-c:a', 'flac', '-compression_level', '12', '-sample_fmt', 's16']
    else:
        file = name + '.m4a'
        codec = ['-c:a', 'aac', '-b:a', '72k', '-movflags', '+faststart']
    path = os.path.join(OUT, file)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(rate), '-ac', '1', '-i', '-'] + codec + [path],
                   input=x.astype(np.float32).tobytes(), check=True)
    rms = 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9)
    print(f'{name:16s} {len(x) / rate:5.2f} s  {rms:6.1f} dB  {os.path.getsize(path) / 1024:5.0f} KB')
    return {'file': file, 'gain': peak, **({'loop': True} if loop else {})}


def main():
    os.makedirs(OUT, exist_ok=True)
    for old in os.listdir(OUT): os.remove(os.path.join(OUT, old))
    info = {}
    for name, (make, gain) in BANK.items(): info[name] = save(name, fade(make(), 0.002, 0.03), gain)
    for name, (make, gain) in LOOPS.items():
        x, seconds = make()
        info[name] = save(name, x[:int(round(seconds * SR))], gain, loop=True)
    json.dump({'rate': SR, 'sounds': info, 'recordings': sorted(credits)}, open(os.path.join(OUT, 'sounds.json'), 'w'), indent=1, ensure_ascii=False)
    print(len(info), 'sounds,', sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT)) // 1024, 'KB')


if __name__ == '__main__':
    main()

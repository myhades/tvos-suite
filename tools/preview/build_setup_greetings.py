# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow", "scipy"]
# ///
"""Bake the tvOS setup assistant's opening and closing pen paths."""
import argparse
import json
from pathlib import Path
import plistlib

import numpy as np
from PIL import Image, ImageDraw
from scipy.interpolate import CubicSpline
from scipy.ndimage import distance_transform_edt, gaussian_filter

ROOT = Path(__file__).resolve().parents[2] / "app/setup"
OUT = ROOT / "assets" / "greetings"
LOCALES = ("en_GB", "ja", "es", "fr", "de", "zh_CN", "zh_TW")
# The Magic Remote has a center button, but no Touch surface.
CONTINUE_HINTS = {
    "fr": "Appuyez sur le bouton central pour continuer.",
    "es": "Pulsa el botón central para continuar.",
    "ja": "続けるには、中央のボタンを押します。",
    "en": "Press the center button to continue.",
    "de": "Drücke die mittlere Taste, um fortzufahren.",
    "zh-Hans": "按下中央按钮以继续。",
    "zh-Hant": "按下中央按鈕來繼續。"
}
START_HINTS = {
    "fr": "Appuyez sur le bouton central pour commencer.",
    "es": "Pulsa el botón central para empezar.",
    "ja": "中央のボタンを押して開始します。",
    "en": "Press the center button to get started.",
    "de": "Drücke zum Starten die mittlere Taste.",
    "zh-Hans": "按下中央按钮以开始使用。",
    "zh-Hant": "按下中央按鈕以開始使用。",
}
# A 135 x 48 spatial index followed by lists of curve offsets and a
# quadratic path table. All offsets are texel indices, never byte offsets.
# Keep the baseline fixed and allow space below the French j for the wipe.
GRID = (135, 48)
ORIGIN = np.array([540, 180])
TILE = 8
TABLE = 49152


def paths(data, closing=False):
    if data["name"] != "Macintosh Skeletal":
        raise ValueError("Expected the tvOS skeletal lettering")
    runs = []
    t = np.linspace(0, 1, 81)[:, None]
    u = 1 - t
    basis = np.hstack((u**3, 3*t*u**2, 3*t*t*u, t**3))
    for stroke in data["strokes"]:
        samples = np.vstack([basis @ np.array([seg[f"p{i}"] for i in range(4)]) for seg in stroke])
        lengths = np.r_[0, np.cumsum(np.linalg.norm(np.diff(samples[:, :2], axis=0), axis=1))]
        steps = np.linspace(0, lengths[-1], int(lengths[-1]/2.5)+1)
        runs.append(np.column_stack([np.interp(steps, lengths, c) for c in samples.T]))
    points = np.vstack(runs)
    x, y, z, r = points.T
    # Design pixels at 1920 x 1080. The closing word is centered and
    # constrained in width. Greetings share a baseline across languages.
    scale = min(.177, 725 / np.ptp(x)) if closing else .229
    x -= (x.max()+x.min())/2
    y[:] = ((y.min()+y.max())/2 + 12/scale if closing else 342) - y
    points[:, :3] *= scale
    r *= (scale * 1.41 if closing else .320) * data["scale"][3]
    return np.split(points, np.cumsum([len(run) for run in runs])[:-1])


def word16(number, extra=0):
    value = round(number)
    return (value >> 8, value & 255, round(extra))


def travel_distances(runs):
    """Distance along the nib path, including brief pen-up intervals."""
    distance = 0.
    times = []
    for i, run in enumerate(runs):
        if i:
            gap = np.linalg.norm(run[0, :2] - runs[i-1][-1, :2])
            # Overlapping end caps form one motion. A jump to a new stroke
            # takes less time than drawing and is capped for distant dots.
            if gap > run[0, 3]:
                distance += min(50., gap * .5)
        lengths = np.linalg.norm(np.diff(run[:, :2], axis=0), axis=1)
        times.append(distance + np.r_[0., np.cumsum(lengths)])
        distance = times[-1][-1]
    return times, distance


def bake(tag, runs):
    points = np.vstack(runs)
    padding = points[:, 3:4]*1.5+2
    bounds = points[:, :2]+ORIGIN
    if np.any(bounds-padding < 0) or np.any(bounds+padding >= np.array(GRID)*TILE):
        raise ValueError(f"{tag}: stroke exceeds the greeting grid")
    grid = [[] for _ in range(GRID[0]*GRID[1])]
    table = []
    times, length = travel_distances(runs)
    # Some strokes are split at a corner without lifting the nib.
    lifts = [np.linalg.norm(a[-1, :2] - b[0, :2]) > .1 for a, b in zip(runs, runs[1:])]
    layers = np.cumsum([1] + lifts)
    for stroke, run, distances in zip(layers, runs, times):
        # Derive the surface tilt before depth is quantized. Adjacent arcs
        # must share the same end slope, including on shallow bends.
        # A dot (the French j) is a zero-length arc with a round nib.
        delta = np.gradient(run[:, :3], axis=0) if len(run)>1 else np.zeros((1,3))
        tilt = delta[:, 2] / np.maximum(1e-6, np.linalg.norm(delta[:, :2], axis=1))
        tilt = np.rint(128 + 127 * np.clip(tilt, -1, 1)).astype(int)
        # Keep each arc short enough for accurate closest-point projection.
        for start in range(0, max(1, len(run)-1), 16):
            arc = run[start:start+17]
            a, b = arc[0], arc[-1]
            mid = (arc[len(arc)//2] + arc[(len(arc)-1)//2])*.5
            segment = TABLE + len(table)
            for x, y, z, radius in (a, mid, b):
                table.extend([word16((x+540)*60, z*3+128), word16((y+180)*128, radius*8)])
            for index in (start, start+len(arc)-1):
                table.append(word16(65535*distances[index]/length, int(stroke)))
            table.append((tilt[start], tilt[start+len(arc)-1], 0))
            pad = max(arc[:,3])*1.5+2
            rect = (arc[:,:2]+ORIGIN)/TILE
            lo = np.maximum(0, np.floor(rect.min(0)-pad/TILE).astype(int))
            hi = np.minimum(GRID, np.ceil(rect.max(0)+pad/TILE).astype(int))
            for j in range(lo[1], hi[1]):
                for i in range(lo[0], hi[0]):
                    grid[j*GRID[0]+i].append(word16(segment))
    tex = np.zeros((512*128, 3), dtype=np.uint8)
    cursor = len(grid)
    for index, cell in enumerate(grid):
        if not cell:
            continue
        if len(cell)>48 or cursor+len(cell)>TABLE:
            raise ValueError(f"{tag}: curve index overflow")
        tex[index] = word16(cursor, len(cell))
        tex[cursor:cursor+len(cell)] = cell
        cursor += len(cell)
    if TABLE + len(table) > len(tex):
        raise ValueError(f"{tag}: curve table overflow")
    tex[TABLE:TABLE+len(table)] = table
    Image.fromarray(tex.reshape(128,512,3)).save(OUT / (tag+'.png'))
    return dict(start=points[0,:2].round(2).tolist(), radius=round(points[0,3],2),
                length=round(float(length), 2))


def collapse_field(shape, knots):
    """Signed distance to a measured intermediate silhouette in logo space."""
    coords = np.array(knots + knots[:1]) - [175, 166]
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(coords, axis=0), axis=1))]
    outline = CubicSpline(s, coords, bc_type="periodic")(np.arange(0, s[-1], .25))
    size = np.array(shape[::-1])
    pixel = (outline / [295, 317] + .5) * size
    mask = Image.new("L", tuple(size))
    ImageDraw.Draw(mask).polygon(list(map(tuple, pixel)), fill=1)
    inside = np.asarray(mask, dtype=bool)
    return gaussian_filter(distance_transform_edt(inside)-distance_transform_edt(~inside), 2)


def main(words):
    OUT.mkdir(exist_ok=True, parents=True)
    metadata = {}
    for tag, word in words.items():
        closing = tag.startswith('welcome-')
        runs = paths(word['data'], closing=closing)
        metadata[tag] = dict(hint=word['hint'], **bake(tag, runs))
    alpha = np.asarray(Image.open(ROOT.parents[1]/'assets/ui/settings-device-mark.png'))[:,:,3]
    mask = np.pad(alpha>127,32)
    sdf = distance_transform_edt(mask)-distance_transform_edt(~mask)
    # The leaf joins the shoulder before the base rounds into a sphere.
    shoulder = collapse_field(mask.shape, [
        (70,172), (89,113), (131,90), (157,88), (169,72),
        (189,49), (216,40), (222,43), (222,80), (239,94),
        (277,132), (286,178), (261,244), (222,279), (175,275),
        (135,281), (111,267)])
    bead = collapse_field(mask.shape, [
        (77,170), (98,109), (147,80), (193,70), (220,74),
        (258,109), (275,166), (252,231), (215,260), (162,264),
        (128,260), (95,228)])
    # Allocate more of the distance field to the thin specular rim. The
    # deeper part is needed only for the transition into the rounded nib.
    distance = gaussian_filter(sdf, 1.1)*.592
    encoded = np.sign(distance)*np.interp(abs(distance), [0,12,76], [0,96,127])
    mark = np.stack((encoded, shoulder, bead), axis=-1)
    Image.fromarray(np.clip(np.rint(mark)+128,0,255).astype('uint8')).save(OUT/'mark.png')
    rows = []
    for tag, word in metadata.items():
        fields = json.dumps(word, ensure_ascii=False, indent=4)
        rows.append(f'    "{tag}": ' + fields.replace('\n', '\n    '))
    header = ('.pragma library\n\n// Generated by build_setup_greetings.py from tvOS Hello '
              'and Welcome. Lettering © Apple Inc.\nvar greetings = {\n')
    (ROOT/'greeting/SetupGreetings.js').write_text(header + ',\n'.join(rows) + '\n};\n', encoding='utf8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('runtime', type=Path, help='tvOS simulator RuntimeRoot')
    parser.add_argument('--hello', type=Path)
    parser.add_argument('--welcome', type=Path)
    args = parser.parse_args()
    app = args.runtime / 'Applications/TVSetup.app'
    assets = args.runtime / 'System/Library/PrivateFrameworks/SetupAssistantSupportUI.framework'
    words = {}
    for locale in LOCALES:
        folder = app / (locale+'.lproj')
        tag = plistlib.loads((folder/'CursiveHello.plist').read_bytes())['language']
        name = locale if locale.startswith("zh_") else tag
        data = json.loads(((args.hello or assets/'Hello')/(name+'.json')).read_bytes())
        words[tag] = dict(hint=CONTINUE_HINTS[tag], data=data)
        if tag in START_HINTS:
            data = json.loads(((args.welcome or assets/'Welcome')/(name+'.json')).read_bytes())
            words['welcome-'+tag] = dict(hint=START_HINTS[tag], data=data)
    main(words)

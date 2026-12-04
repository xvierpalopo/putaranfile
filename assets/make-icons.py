"""Builds every logo asset from one source image (any size, square, the donut centred on a flat background).

    python assets/make-icons.py [path/to/logo.png|jpg] [--crop 0.72] [--apply-accent]

With no path it uses assets/PutaranFile-icon-source.* . The source file is only ever READ (a copy is kept in assets/); this script never deletes anything.

Writes (Pillow only):
  assets/PutaranFile-icon.png                          1024 px squircle master (also the source for a macOS .icns)
  windows/PutaranFile.App/Assets/logo.png              256 px squircle, shown inside the app
  windows/PutaranFile.App/Assets/PutaranFile.ico       16/24/32/48/64/128/256, PNG frames
and prints the background colour sampled from the image's border (the app's default accent).
--crop: the part of the source (fraction of its width) kept around the centre; tighter reads better at 16 px.
"""
import io, struct, sys
from pathlib import Path
from PIL import Image, ImageStat

import shutil
root = Path(__file__).resolve().parent.parent
args = [a for a in sys.argv[1:] if not a.startswith("--") and not a.replace(".", "").isdigit()]
if args: path = Path(args[0])
else:
    found = sorted((root / "assets").glob("PutaranFile-icon-source.*"))
    if not found: sys.exit("no source image: pass a path or put assets/PutaranFile-icon-source.jpg")
    path = found[0]
if not path.is_file(): sys.exit(f"not a file: {path}")
src = Image.open(path).convert("RGB")
keep = root / "assets" / ("PutaranFile-icon-source" + path.suffix.lower())
if path.resolve() != keep.resolve() and not keep.exists(): shutil.copy2(path, keep)  # a clean copy of the original, next to the master
frac = float(sys.argv[sys.argv.index("--crop") + 1]) if "--crop" in sys.argv else 0.72

w, h = src.size; b = max(w // 32, 4)
strips = [src.crop((0, 0, w, b)), src.crop((0, h - b, w, h)), src.crop((0, 0, b, h)), src.crop((w - b, 0, w, h))]
r, g, bl = [sum(ImageStat.Stat(s).median[i] for s in strips) / 4 for i in range(3)]
hexs = "%02X%02X%02X" % (round(r), round(g), round(bl))
print("background colour: #" + hexs)

half = int(min(w, h) * frac / 2); cx, cy = w // 2, h // 2
crop = src.crop((cx - half, cy - half, cx + half, cy + half)).resize((1024, 1024), Image.LANCZOS)

def squircle(n, p=5.0, ss=4):
    S = n * ss; m = Image.new("L", (S, S), 0); px = m.load()
    for y in range(S):
        v = abs((y + .5) / S * 2 - 1) ** p
        for x in range(S):
            if abs((x + .5) / S * 2 - 1) ** p + v <= 1: px[x, y] = 255
    return m.resize((n, n), Image.LANCZOS)

def icon(n):
    im = crop.resize((n, n), Image.LANCZOS).convert("RGBA"); im.putalpha(squircle(n)); return im

icon(1024).save(root / "assets" / "PutaranFile-icon.png")
assets = root / "windows" / "PutaranFile.App" / "Assets"; assets.mkdir(parents=True, exist_ok=True)
icon(256).save(assets / "logo.png")
ents = []
for s in (16, 24, 32, 48, 64, 128, 256):
    buf = io.BytesIO(); icon(s).save(buf, "PNG"); ents.append((s, buf.getvalue()))
out = struct.pack("<HHH", 0, 1, len(ents)); off = 6 + 16 * len(ents); body = b""
for s, d in ents:
    out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(d), off + len(body)); body += d
(assets / "PutaranFile.ico").write_bytes(out + body)
print("ok")

if "--apply-accent" in sys.argv:
    # the sampled colour becomes the light-mode accent (Ungu); the dark-mode accent is the same hue mixed 38 % toward white
    light = (round(r), round(g), round(bl)); dark = tuple(round(c + (255 - c) * 0.38) for c in light)
    prefs = root / "windows" / "PutaranFile.Core" / "Preferences.cs"; text = prefs.read_text(encoding="utf-8")
    import re
    new, n = re.subn(r"AccentChoice\.Ungu => dark \? 0x[0-9A-Fa-f]{6}u : 0x[0-9A-Fa-f]{6}u", "AccentChoice.Ungu => dark ? 0x%02X%02X%02Xu : 0x%02X%02X%02Xu" % (dark + light), text)
    if n == 1: prefs.write_text(new, encoding="utf-8"); print("accent set: light #%s, dark #%02X%02X%02X" % (hexs, *dark))
    else: print("accent line not found in Preferences.cs; not changed")

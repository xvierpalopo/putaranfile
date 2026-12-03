"""Edge presets + the green-screen preset, without models: pure alpha maths and a real ffmpeg encode of synthetic frames."""
import subprocess
import sys

import numpy as np

from conftest import ROOT, ffprobe, run_cli

sys.path.insert(0, str(ROOT))
from smart_rembg import edge  # noqa: E402


def _disc(n=200, soft=14):
    yy, xx = np.mgrid[:n, :n]
    return np.clip((n / 3 - np.hypot(yy - n / 2, xx - n / 2)) / soft + 0.5, 0, 1).astype(np.float32)


def _soft_px(a):
    return int(((a > 0.05) & (a < 0.95)).sum())


def test_edge_presets_order():
    a = _disc()
    halus, std, ketat = (edge.shape(a, m) for m in edge.MODES)
    assert std is a  # standar must not touch the alpha at all
    assert ketat.sum() < std.sum() < halus.sum() + 1  # ketat pulls the edge in; halus does not eat the subject
    assert _soft_px(ketat) < _soft_px(std) < _soft_px(halus)  # ketat = crisper band, halus = wider feather
    for m in (halus, ketat):
        assert m.dtype == np.float32 and 0 <= m.min() and m.max() <= 1 and m[100, 100] == 1 and m[0, 0] == 0


def test_cli_accepts_new_options(tmp_path):
    code, ev, _ = run_cli("video", tmp_path / "nope.mp4", "-o", tmp_path / "o", "--format", "mp4-greenscreen", "--edge-mode", "ketat")
    assert code == 2 and ev[-1]["code"] == "E_INPUT"  # parsed fine, then failed on the missing input
    code, _, err = run_cli("photo", tmp_path / "x.jpg", "-o", tmp_path / "o.png", "--edge-mode", "bogus")
    assert code == 2 and "usage" in err.lower()


def test_greenscreen_encode(tmp_path):
    """Subject over #00FF00 -> H.264 yuv420p .mp4 with the audio kept; background really is green."""
    from smart_rembg import runtime, video

    w, h, n = 320, 180, 12
    src = tmp_path / "src.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", f"color=c=red:s={w}x{h}:r=12:d=1", "-f", "lavfi", "-i",
                    "sine=frequency=440:sample_rate=44100:duration=1", "-c:v", "libx264", "-c:a", "aac", "-shortest", str(src)], check=True)
    alpha = np.zeros((h, w), np.uint8)
    alpha[60:120, 100:220] = 255  # opaque red box, the rest transparent
    rgb = np.zeros((h, w, 3), np.uint8)
    rgb[alpha > 0] = (255, 0, 0)
    out = str(tmp_path / "o_greenscreen.mp4")
    p, tmp, final = video._start_encoder("mp4-greenscreen", w, h, 12, str(src), "aac", out)
    for _ in range(n):
        p.stdin.write(video.over_green(rgb, alpha))
    p.stdin.close()
    assert p.wait() == 0, p.stderr.read()
    runtime.finish(tmp, final)
    streams = ffprobe(out)
    v = next(s for s in streams if s["codec_type"] == "video")
    assert v["codec_name"] == "h264" and v["pix_fmt"] == "yuv420p" and (v["width"], v["height"]) == (w, h)
    assert any(s["codec_type"] == "audio" and s["codec_name"] == "aac" for s in streams)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", out, "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, check=True).stdout
    f = np.frombuffer(raw, np.uint8).reshape(h, w, 3).astype(int)
    r, g, b = f[10, 10]  # background corner
    assert g > 235 and r < 20 and b < 20, (r, g, b)
    r, g, b = f[90, 160]  # subject
    assert r > 200 and g < 60 and b < 60, (r, g, b)

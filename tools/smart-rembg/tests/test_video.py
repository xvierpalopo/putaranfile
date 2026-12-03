"""Video end-to-end (needs models): ProRes 4444 + HEVC alpha, alpha is real, audio intact."""
import json
import shutil
import subprocess
import sys

import cv2
import numpy as np
import pytest
from PIL import Image

from conftest import OUT, ROOT, ffprobe, run_cli


def _audio_md5(path):
    return subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-map", "0:a", "-f", "md5", "-"],
                          capture_output=True, text=True, check=True).stdout.strip()


def _rgba_at(path, t):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", str(t), "-i", str(path), "-frames:v", "1", "-f", "rawvideo",
                          "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(720, 1280, 4)


def _alpha_at(path, t):
    return _rgba_at(path, t)[..., 3]


def test_clean_rgb_unit():
    """Pure logic, no models: no background colour left under alpha==0 or in the soft edge; premultiply is exact."""
    sys.path.insert(0, str(ROOT))
    from smart_rembg.video import decontaminate, pack

    n = 96
    yy, xx = np.mgrid[:n, :n]
    a = np.clip((24 - np.hypot(yy - n / 2, xx - n / 2)) / 6 + 0.5, 0, 1).astype(np.float32)  # disc, 6 px soft edge
    red, blue = np.array([200, 40, 40], np.float32), np.array([30, 60, 220], np.float32)
    frame = (a[..., None] * red + (1 - a[..., None]) * blue).round().astype(np.uint8)  # edge mixed with the background
    alpha = (a * 255 + 0.5).astype(np.uint8)

    rgb = decontaminate(frame, alpha)
    assert (rgb[alpha == 0] == 0).all()
    solid = alpha == 255
    assert (rgb[solid] == frame[solid]).all()
    band = (alpha > 25) & (alpha < 230)
    assert band.sum() > 100
    # the blue of the background is gone from the soft edge: closer to the object's red than the source was
    assert np.abs(rgb[band] - red).mean() < 0.25 * np.abs(frame[band] - red).mean()

    straight = np.frombuffer(pack(rgb, alpha, False), np.uint8).reshape(n, n, 4)
    prem = np.frombuffer(pack(rgb, alpha, True), np.uint8).reshape(n, n, 4)
    assert (straight[..., :3] == rgb).all() and (prem[..., 3] == alpha).all()
    assert (prem[alpha == 0][:, :3] == 0).all()
    want = (rgb.astype(np.float32) * alpha[..., None] / 255).round()
    assert np.abs(prem[..., :3].astype(np.float32) - want).max() <= 1


def test_video_both_formats(clip, cutout):
    stem = OUT / "video_test"
    code, ev, err = run_cli("video", clip, "-o", stem)
    assert code == 0, err
    assert ev[0]["event"] == "start" and ev[-1]["event"] == "done" and len(ev[-1]["outputs"]) == 2
    pct = [e["pct"] for e in ev if e["event"] == "progress"]
    assert pct == sorted(pct) and pct[-1] == 100

    prores, hevc = ev[-1]["outputs"]
    v = ffprobe(prores)[0]
    assert v["codec_name"] == "prores" and v["profile"] == "4444" and "yuva" in v["pix_fmt"]  # alpha pix_fmt
    assert (v["width"], v["height"]) == (1280, 720)
    h = ffprobe(hevc)[0]
    assert h["codec_name"] == "hevc" and h["codec_tag_string"] == "hvc1"

    # alpha is real: transparent corner, opaque object, and the opaque area matches the known overlay geometry
    c = np.asarray(Image.open(cutout))[..., 3]
    expected = (c > 127).mean() * (c.shape[1] * 520 / c.shape[0]) * 520 / (1280 * 720)
    a = _alpha_at(prores, 1.5)
    assert a[:40, :40].max() < 10 and a.max() == 255
    assert abs((a > 127).mean() - expected) < 0.15 * expected

    # no background colour hidden under the transparent area (the source background is a bright blue/purple gradient).
    # Erode the zero-alpha area: lossy codecs ring a few px around the object, that is not the background leaking.
    rgba = _rgba_at(prores, 1.5)
    k = cv2.getStructuringElement(cv2.MORPH_RECT, (17, 17))
    clear = cv2.erode((rgba[..., 3] == 0).astype(np.uint8), k).astype(bool)
    assert clear.sum() > 100_000
    assert rgba[clear][:, :3].max() <= 3, rgba[clear][:, :3].max(0)  # ProRes 4444: RGB(0,0,0) under alpha==0
    # HEVC alpha is premultiplied, so even the base layer ffmpeg can see must be black there
    base = _rgba_at(hevc, 1.5)[..., :3]
    assert base[clear].max() <= 8, base[clear].max(0)

    # one frame for the eyes: straight-alpha ProRes composited on black | white
    al = rgba[..., 3:4].astype(np.float32) / 255
    over = lambda bg: (rgba[..., :3] * al + bg * (1 - al)).round().astype(np.uint8)
    Image.fromarray(np.hstack([over(0.0), over(255.0)])).save(OUT / "video_frame_1.5s_black_white.png")

    # HEVC alpha: ffmpeg cannot decode Apple's alpha layer, so ask Apple's decoder (AVFoundation)
    if shutil.which("swift"):
        r = subprocess.run(["swift", str(ROOT / "tests" / "alpha_probe.swift"), hevc, "1.5"], capture_output=True,
                           text=True, check=True)
        probe = json.loads(r.stdout.strip().splitlines()[-1])
        assert probe["containsAlpha"] and probe["alphaMax"] == 255
        assert abs(probe["opaqueFrac"] - expected) < 0.15 * expected

    # audio intact: same decoded samples as the source in both outputs
    src = _audio_md5(clip)
    assert _audio_md5(prores) == src and _audio_md5(hevc) == src


def test_webm_alpha(clip):
    """The lightweight transparent preset of Windows (VP9 + alpha plane, Opus audio): real alpha, black under alpha==0."""
    code, ev, err = run_cli("video", clip, "-o", OUT / "webm_test", "--format", "webm-alpha")
    assert code == 0, err
    webm = ev[-1]["outputs"][0]
    assert webm.endswith("_webm_alpha.webm") and len(ev[-1]["outputs"]) == 1
    streams = ffprobe(webm)
    v = streams[0]
    assert v["codec_name"] == "vp9" and v["tags"].get("alpha_mode") == "1" and (v["width"], v["height"]) == (1280, 720)
    assert streams[1]["codec_name"] == "opus"  # AAC is not allowed in WebM: re-encoded

    # ffmpeg's native VP9 decoder ignores the alpha plane; libvpx's reads it
    raw = subprocess.run(["ffmpeg", "-v", "error", "-c:v", "libvpx-vp9", "-ss", "1.5", "-i", webm, "-frames:v", "1",
                          "-f", "rawvideo", "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
    rgba = np.frombuffer(raw, np.uint8).reshape(720, 1280, 4)
    a = rgba[..., 3]
    assert a[:40, :40].max() < 10 and a.max() == 255
    clear = cv2.erode((a == 0).astype(np.uint8), cv2.getStructuringElement(cv2.MORPH_RECT, (17, 17))).astype(bool)
    assert clear.sum() > 100_000
    assert rgba[clear][:, :3].max() <= 24, rgba[clear][:, :3].max(0)  # clean black, no source background under the hole

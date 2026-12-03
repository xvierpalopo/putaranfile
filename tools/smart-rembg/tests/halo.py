"""White-halo measurement + `python tests/halo.py <photo> [outdir]` report (runs the sidecar, writes inspectable images).

Halo = background white left in the foreground colour at the object's edge. Compared against a naive cut-out that
uses the SAME alpha but the original pixel colours, so the number isolates what decontamination removed.
"""
import json
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
LUMA = np.array([0.2126, 0.7152, 0.0722])


def _ring(alpha: np.ndarray, px: int = 3) -> np.ndarray:
    """Pixels the white background could have bled into: soft pixels + opaque pixels within px of the edge."""
    a = alpha.astype(np.float32) / 255
    solid = (a > 0.5).astype(np.uint8)
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * px + 1, 2 * px + 1))
    return ((solid - cv2.erode(solid, k)).astype(bool)) | ((a > 0.02) & (a < 0.98))


def stats(fg_rgb: np.ndarray, alpha: np.ndarray) -> dict:
    """Edge colour vs the object's own colour a few px further in (local, so bright metal/specular parts are fair)."""
    f = fg_rgb.astype(np.float32)
    dist = cv2.distanceTransform((alpha > 127).astype(np.uint8), cv2.DIST_L2, 3)
    ring = _ring(alpha)
    ref_mask = ((dist >= 6) & (dist <= 14)).astype(np.float32)
    num = cv2.GaussianBlur(f * ref_mask[..., None], (0, 0), 12)
    den = cv2.GaussianBlur(ref_mask, (0, 0), 12)
    valid = ring & (den > 1e-3)
    ref = num / np.maximum(den, 1e-6)[..., None]
    lum, rlum = f @ LUMA, ref @ LUMA
    excess = np.clip(lum - rlum, 0, None)[valid]
    white = ((f.min(2) > 200) & (rlum < 110))[valid]  # near-white edge pixel next to a dark interior = classic halo
    shown = f[ring] * (alpha[ring, None] / 255.0)  # what the edge looks like over pure black
    return {
        "ring_px": int(ring.sum()),
        "mean_excess_luma": round(float(excess.mean()), 2),
        "p95_excess_luma": round(float(np.percentile(excess, 95)), 2),
        "white_fringe_pct": round(100 * float(white.mean()), 3),
        "ring_mean_rgb_on_black": [round(float(c), 1) for c in shown.mean(0)],
    }


def analyse(src_rgb: np.ndarray, rgba: np.ndarray) -> dict:
    alpha = rgba[..., 3]
    return {"ours": stats(rgba[..., :3], alpha), "naive_same_alpha": stats(src_rgb, alpha)}


def on_black(rgb: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    return (rgb.astype(np.float32) * (alpha[..., None] / 255.0) + 0.5).astype(np.uint8)


def report(photo: str, outdir: str, name: str | None = None) -> dict:
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    name = name or Path(photo).stem
    png = out / f"{name}_rgba.png"
    subprocess.run([str(ROOT / "smart-rembg"), "photo", photo, "-o", str(png)], check=True, stdout=subprocess.DEVNULL)
    rgba = np.asarray(Image.open(png).convert("RGBA"))
    src = ImageOps.exif_transpose(Image.open(photo)).convert("RGB")
    src = np.asarray(src.resize(rgba.shape[1::-1]) if src.size != rgba.shape[1::-1] else src)
    a = rgba[..., 3]
    Image.fromarray(on_black(rgba[..., :3], a)).save(out / f"{name}_on_black.png")
    Image.fromarray(on_black(src, a)).save(out / f"{name}_naive_on_black.png")
    # 4x zoom of the edge spot where decontamination changed the most, naive | ours
    d = cv2.blur(np.abs(src.astype(np.float32) - rgba[..., :3]).mean(2) * (_ring(a)), (25, 25))
    y, x = np.unravel_index(int(d.argmax()), d.shape)
    y0, x0 = max(0, min(y - 50, a.shape[0] - 100)), max(0, min(x - 50, a.shape[1] - 100))
    crop = lambda im: cv2.resize(im[y0:y0 + 100, x0:x0 + 100], None, fx=4, fy=4, interpolation=cv2.INTER_NEAREST)
    Image.fromarray(np.hstack([crop(on_black(src, a)), crop(on_black(rgba[..., :3], a))])).save(out / f"{name}_edge_compare.png")
    res = analyse(src, rgba)
    res["files"] = {k: str(out / f"{name}_{k}.png") for k in ("rgba", "on_black", "naive_on_black", "edge_compare")}
    return res


if __name__ == "__main__":
    print(json.dumps(report(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else str(ROOT / "out")), indent=2))

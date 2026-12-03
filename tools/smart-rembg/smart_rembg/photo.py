"""Photo: BiRefNet alpha -> pymatting foreground decontamination -> RGBA PNG."""
import os

import cv2
import numpy as np
from PIL import Image, ImageOps

from . import edge, models, runtime
from .runtime import emit

MAX_EDGE = 4096  # shortcut: pymatting cost grows with pixels; output is downscaled above this, lift when needed
MEAN, STD = np.array([0.485, 0.456, 0.406], np.float32), np.array([0.229, 0.224, 0.225], np.float32)


def birefnet_alpha(rgb: np.ndarray) -> np.ndarray:
    """rgb uint8 HxWx3 -> float32 HxW in [0,1] at the input size."""
    import onnxruntime as ort

    ep = os.environ.get("SMART_REMBG_EP", "cpu")  # "coreml" = try CoreML EP first (see HANDOFF for the verdict)
    providers = (["CoreMLExecutionProvider"] if ep == "coreml" else []) + ["CPUExecutionProvider"]
    opts = ort.SessionOptions()
    opts.log_severity_level = 3
    sess = ort.InferenceSession(str(models.BIREFNET), opts, providers=providers)
    h, w = rgb.shape[:2]
    x = cv2.resize(rgb, (1024, 1024), interpolation=cv2.INTER_AREA).astype(np.float32) / 255.0
    x = ((x - MEAN) / STD).transpose(2, 0, 1)[None].astype(np.float32)
    pred = sess.run(None, {sess.get_inputs()[0].name: x})[0][0, 0]
    pred = 1.0 / (1.0 + np.exp(-pred))
    pred = (pred - pred.min()) / max(float(pred.max() - pred.min()), 1e-8)
    return np.clip(cv2.resize(pred, (w, h), interpolation=cv2.INTER_LINEAR), 0, 1).astype(np.float32)


def run(inp: str, out: str, edge_mode: str = "standar") -> None:
    img = ImageOps.exif_transpose(Image.open(inp)).convert("RGB")
    img.thumbnail((MAX_EDGE, MAX_EDGE), Image.LANCZOS)
    rgb = np.asarray(img)
    emit("progress", stage="mask", pct=5)
    alpha = edge.shape(birefnet_alpha(rgb), edge_mode)
    emit("progress", stage="matting", pct=50)
    from pymatting import estimate_foreground_ml

    fg = estimate_foreground_ml(rgb / 255.0, alpha.astype(np.float64))
    rgba = np.dstack([np.clip(fg, 0, 1), alpha])
    tmp = runtime.partial(out)
    Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA").save(tmp, format="PNG")
    runtime.finish(tmp, out)
    emit("progress", stage="encode", pct=100)

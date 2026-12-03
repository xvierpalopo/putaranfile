"""Photo: BiRefNet alpha -> pymatting foreground decontamination -> RGBA PNG."""
import sys

import cv2
import numpy as np
from PIL import Image, ImageOps

from . import edge, hardware, models, runtime
from .runtime import emit

MAX_EDGE = 4096  # shortcut: pymatting cost grows with pixels; output is downscaled above this, lift when needed
MEAN, STD = np.array([0.485, 0.456, 0.406], np.float32), np.array([0.229, 0.224, 0.225], np.float32)


def _infer(providers: list[str], x: np.ndarray) -> np.ndarray:
    import onnxruntime as ort

    opts = ort.SessionOptions()
    opts.log_severity_level = 3
    if "DmlExecutionProvider" in providers:  # required by the DirectML EP
        opts.enable_mem_pattern = False
        opts.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL
    sess = ort.InferenceSession(str(models.BIREFNET), opts, providers=providers)
    return sess.run(None, {sess.get_inputs()[0].name: x})[0][0, 0]


def birefnet_alpha(rgb: np.ndarray, device: str = "auto") -> np.ndarray:
    """rgb uint8 HxWx3 -> float32 HxW in [0,1] at the input size. GPU backends fall back to CPU if they fail."""
    import onnxruntime as ort

    hw = hardware.detect(device)
    if hw["vendor"] == "nvidia":
        try:
            import torch  # noqa: F401 - its CUDA/cuDNN DLLs are what onnxruntime-gpu loads (only present in the full profile)
        except ImportError:
            pass
    providers = hardware.onnx_providers(hw, ort.get_available_providers())
    h, w = rgb.shape[:2]
    x = cv2.resize(rgb, (1024, 1024), interpolation=cv2.INTER_AREA).astype(np.float32) / 255.0
    x = ((x - MEAN) / STD).transpose(2, 0, 1)[None].astype(np.float32)
    try:
        pred = _infer(providers, x)
    except Exception as e:  # noqa: BLE001 - a GPU/driver problem must cost speed, never the result
        if providers == ["CPUExecutionProvider"]:
            raise
        print(f"warning: {providers[0]} failed ({type(e).__name__}: {e}); using CPU", file=sys.stderr)
        pred = _infer(["CPUExecutionProvider"], x)
    pred = 1.0 / (1.0 + np.exp(-pred))
    pred = (pred - pred.min()) / max(float(pred.max() - pred.min()), 1e-8)
    return np.clip(cv2.resize(pred, (w, h), interpolation=cv2.INTER_LINEAR), 0, 1).astype(np.float32)


def run(inp: str, out: str, edge_mode: str = "standar", device: str = "auto") -> None:
    img = ImageOps.exif_transpose(Image.open(inp)).convert("RGB")
    img.thumbnail((MAX_EDGE, MAX_EDGE), Image.LANCZOS)
    rgb = np.asarray(img)
    emit("progress", stage="mask", pct=5)
    alpha = edge.shape(birefnet_alpha(rgb, device), edge_mode)
    emit("progress", stage="matting", pct=50)
    from pymatting import estimate_foreground_ml

    fg = estimate_foreground_ml(rgb / 255.0, alpha.astype(np.float64))
    rgba = np.dstack([np.clip(fg, 0, 1), alpha])
    tmp = runtime.partial(out)
    Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA").save(tmp, format="PNG")
    runtime.finish(tmp, out)
    emit("progress", stage="encode", pct=100)

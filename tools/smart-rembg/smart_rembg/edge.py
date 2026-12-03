"""Edge sharpness presets: how tight the cut-out hugs the subject. Pure alpha maths, no models."""
import cv2
import numpy as np

MODES = ("halus", "standar", "ketat")


def shape(alpha: np.ndarray, mode: str) -> np.ndarray:
    """alpha float32 HxW in [0,1] -> same, reshaped. standar = untouched.

    halus: feather the edge (blur), keeps hair and fur soft.
    ketat: contrast curve + 1 px (scaled) erode + a hair of feather, so no fringe of background survives.
    shortcut: fixed strengths scaled by resolution; expose a numeric slider only if the 3 presets prove too coarse.
    """
    if mode == "standar":
        return alpha
    px = max(1.0, min(alpha.shape) / 720)  # strengths are tuned at 720p and grow with the image
    if mode == "halus":
        return np.clip(cv2.GaussianBlur(alpha, (0, 0), 1.2 * px), 0, 1)
    if mode == "ketat":
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * round(px) + 1,) * 2)
        a = cv2.erode(np.clip((alpha - 0.5) * 1.8 + 0.5, 0, 1), k)  # steeper around 0.5, then pull the edge in
        return np.clip(cv2.GaussianBlur(a, (0, 0), 0.6 * px), 0, 1)
    raise ValueError(f"unknown edge mode {mode!r}")

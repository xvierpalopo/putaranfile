"""Video: first-frame BiRefNet mask -> MatAnyone (mps) -> RGBA frames piped into ffmpeg (ProRes 4444 / HEVC alpha).

Frames stream decoder -> model -> encoders through pipes: nothing is written per frame (disk is scarce).
"""
import os

os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")  # must be set before torch is imported

import gc
import json
import shutil
import subprocess
import sys
from fractions import Fraction

import cv2
import numpy as np

from . import edge, hardware, models, runtime
from .photo import birefnet_alpha
from .runtime import Fail, emit

FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
N_WARMUP = 10  # MatAnyone's default: the first frame is replayed to settle its memory
R = 10  # erode/dilate radius of the first-frame mask (MatAnyone's default)
SUFFIX = {"prores4444": "prores4444.mov", "hevc-alpha": "hevc_alpha.mov", "mp4-greenscreen": "greenscreen.mp4",
          "webm-alpha": "webm_alpha.webm"}  # `_<suffix>`
VIDEO_OPTS = {
    "prores4444": ["-c:v", "prores_ks", "-profile:v", "4444", "-pix_fmt", "yuva444p10le", "-vendor", "apl0"],
    "hevc-alpha": ["-c:v", "hevc_videotoolbox", "-alpha_quality", "0.9", "-q:v", "65", "-pix_fmt", "bgra",
                   "-tag:v", "hvc1"],
    # straight alpha in a real alpha plane; the decontaminated frames are black wherever alpha == 0
    "webm-alpha": ["-c:v", "libvpx-vp9", "-pix_fmt", "yuva420p", "-b:v", "0", "-crf", "24", "-auto-alt-ref", "0",
                   "-row-mt", "1", "-deadline", "good", "-cpu-used", "3"],
}
AUDIO_COPY = {"aac", "alac", "mp3", "ac3", "pcm_s16le", "pcm_s24le"}  # legal in .mov, so kept bit-exact
AUDIO_COPY_MP4 = {"aac", "mp3", "ac3"}  # PCM/ALAC do not belong in .mp4: those are re-encoded to AAC
AUDIO_COPY_WEBM = {"opus", "vorbis"}  # anything else becomes Opus
GREEN = np.array([0, 255, 0], np.uint16)  # chroma-key background of the mp4-greenscreen preset


def _fps(s: dict) -> Fraction:
    for k in ("avg_frame_rate", "r_frame_rate"):
        try:
            f = Fraction(s[k])
            if f > 0:
                return f
        except (KeyError, ZeroDivisionError, ValueError):
            pass
    return Fraction(30)


def probe(path: str):
    r = subprocess.run([FFPROBE, "-v", "error", "-print_format", "json", "-show_streams", path],
                       capture_output=True, text=True)
    if r.returncode:
        raise Fail("E_INPUT", f"ffprobe cannot read {path}: {r.stderr.strip()}", 2)
    streams = json.loads(r.stdout)["streams"]
    v = next((s for s in streams if s["codec_type"] == "video"), None)
    if v is None:
        raise Fail("E_INPUT", f"no video stream in {path}", 2)
    a = next((s for s in streams if s["codec_type"] == "audio"), None)
    w, h = v["width"], v["height"]
    rot = next((int(d["rotation"]) for d in v.get("side_data_list", []) if "rotation" in d), 0)
    if abs(rot) % 180 == 90:  # ffmpeg auto-rotates on decode
        w, h = h, w
    fps = _fps(v)
    total = int(v.get("nb_frames") or 0) or int(float(v.get("duration") or 0) * fps)
    return w, h, fps, max(total, 1), (a or {}).get("codec_name")


def decontaminate(frame: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    """Straight-alpha RGB with no source background in it: black under alpha==0, and soft edge pixels take the colour
    of the solid interior next to them (normalised Gaussian blur) instead of their own background-mixed colour.

    shortcut: propagated interior colour, not real matting; hair-thin detail with no solid pixel nearby keeps its
    source colour. Upgrade to pymatting per frame only if edges still fringe (it costs seconds per frame).
    """
    f = frame.astype(np.float32)
    solid = (alpha >= 250).astype(np.float32)
    s = max(2.0, min(alpha.shape) / 250)  # edge band is a few px wide and grows with resolution
    blur = cv2.GaussianBlur(np.dstack([f * solid[..., None], solid]), (0, 0), s)  # colour sum + weight in one pass
    den = blur[..., 3:]
    est = np.where(den > 1e-4, blur[..., :3] / np.maximum(den, 1e-6), f)
    keep = np.clip((alpha.astype(np.float32) / 255 - 0.9) / 0.08, 0, 1)[..., None]  # 1 = source colour is clean enough
    out = f * keep + est * (1 - keep)
    out[alpha == 0] = 0
    return np.clip(out + 0.5, 0, 255).astype(np.uint8)


def over_green(rgb: np.ndarray, alpha: np.ndarray) -> bytes:
    """rgba bytes (alpha 255) of the subject composited over #00FF00, for the opaque H.264 preset."""
    a = alpha[..., None].astype(np.uint16)
    out = (rgb.astype(np.uint16) * a + GREEN * (255 - a) + 127) // 255
    return np.dstack([out.astype(np.uint8), np.full(alpha.shape, 255, np.uint8)]).tobytes()


def _h264_opts(device: str = "auto") -> list[str]:
    """NVENC / AMF / QSV when this GPU has it and ffmpeg can really use it, else libx264 (best edges for chroma keying), else
    Apple's hardware encoder."""
    return hardware.h264_options(hardware.pick_h264(hardware.detect(device), FFMPEG))


def pack(rgb: np.ndarray, alpha: np.ndarray, premultiply: bool) -> bytes:
    """rgba bytes for ffmpeg. Apple's HEVC-with-alpha encoder (VideoToolbox) wants premultiplied colour; ProRes 4444 stays straight."""
    if premultiply:
        rgb = ((rgb.astype(np.uint16) * alpha[..., None] + 127) // 255).astype(np.uint8)
    return np.dstack([rgb, alpha]).tobytes()


def _start_encoder(kind, w, h, fps, src, acodec, final, device="auto"):
    container = {"mp4-greenscreen": "mp4", "webm-alpha": "webm"}.get(kind, "mov")
    copy = {"mp4": AUDIO_COPY_MP4, "webm": AUDIO_COPY_WEBM, "mov": AUDIO_COPY}[container]
    audio = ["-c:a", "copy"] if acodec in copy else ["-c:a", "libopus", "-b:a", "160k"] if container == "webm" \
        else ["-c:a", "aac", "-b:a", "256k"]
    tmp = runtime.partial(final)
    cmd = [FFMPEG, "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{w}x{h}",
           "-framerate", str(fps), "-i", "pipe:0", "-i", src, "-map", "0:v", "-map", "1:a?",
           *(_h264_opts(device) if kind == "mp4-greenscreen" else VIDEO_OPTS[kind]), *audio, "-f", container, tmp]
    return runtime.spawn(cmd, stdin=subprocess.PIPE, stderr=subprocess.PIPE), tmp, final


def _matanyone(device: str = "auto"):
    sys.path.insert(0, str(models.VENDOR))
    import torch
    from matanyone.inference.inference_core import InferenceCore
    from matanyone.utils.device import get_default_device

    dev = torch.device("cpu") if hardware.detect(device)["video"] == "cpu" else get_default_device()
    return InferenceCore(str(models.MATANYONE_DIR), device=dev), dev  # str -> MatAnyone.from_pretrained(dir)


def run(inp: str, stem: str, formats: list[str], max_size: int, edge_mode: str = "standar", device: str = "auto") -> list[str]:
    cpu = hardware.detect(device)["video"] == "cpu"
    if cpu:  # vendor/MatAnyone asks torch for a GPU by itself (at import and in its autocast helper): hide it
        os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    import torch
    if cpu:  # same for a Mac's GPU, which no environment variable hides; this process runs one job
        torch.backends.mps.is_available = lambda: False

    W, H, fps, total, acodec = probe(inp)
    emit("progress", stage="mask", pct=0)
    dec = runtime.spawn([FFMPEG, "-v", "error", "-i", inp, "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"],
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def read():
        buf = dec.stdout.read(W * H * 3)
        return np.frombuffer(buf, np.uint8).reshape(H, W, 3).copy() if len(buf) == W * H * 3 else None

    first = read()
    if first is None:
        raise Fail("E_INPUT", f"no decodable frames: {dec.stderr.read().decode(errors='replace')}", 2)
    mask0 = (birefnet_alpha(first, device) > 0.5).astype(np.uint8) * 255
    gc.collect()  # drop the 1 GB ONNX session before the torch model loads
    emit("progress", stage="mask", pct=5)

    proc, dev = _matanyone(device)
    from matanyone.utils.inference_utils import gen_dilate, gen_erosion

    w2, h2 = W, H
    if max_size > 0 and min(W, H) > max_size:  # model runs smaller, alpha is upscaled back to full size
        w2, h2 = int(W / min(W, H) * max_size), int(H / min(W, H) * max_size)

    def tensor(fr):
        s = fr if (w2, h2) == (W, H) else cv2.resize(fr, (w2, h2), interpolation=cv2.INTER_AREA)
        return (torch.from_numpy(s).to(dev).permute(2, 0, 1).float() / 255.0).contiguous()  # strided input crashes MPS on macOS 14

    m = gen_erosion(gen_dilate(mask0, R, R), R, R)
    if (w2, h2) != (W, H):
        m = cv2.resize(m, (w2, h2), interpolation=cv2.INTER_NEAREST)
    mask_t = torch.from_numpy(m).float().to(dev)
    emit("progress", stage="matting", pct=10)

    encs = [_start_encoder(k, W, H, fps, inp, acodec, f"{stem}_{SUFFIX[k]}", device) for k in formats]
    written = 0

    def put(out_prob, frame):
        nonlocal written
        a = proc.output_prob_to_mask(out_prob).detach().float().cpu().numpy()
        if a.shape != (H, W):
            a = cv2.resize(a, (W, H), interpolation=cv2.INTER_LINEAR)
        a = edge.shape(np.clip(a, 0, 1), edge_mode)
        a8 = np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8)
        rgb = decontaminate(frame, a8)
        for kind, (p, _, _) in zip(formats, encs):
            try:
                p.stdin.write(over_green(rgb, a8) if kind == "mp4-greenscreen" else pack(rgb, a8, kind == "hevc-alpha"))
            except BrokenPipeError:
                raise Fail("E_FFMPEG", p.stderr.read().decode(errors="replace") or "encoder exited early")
        written += 1
        emit("progress", stage="matting", pct=min(95, 10 + 85 * written // total))

    with torch.inference_mode():
        img = tensor(first)
        out = proc.step(img, mask_t, objects=[1])
        out = proc.step(img, first_frame_pred=True)
        for _ in range(N_WARMUP):  # the last warm-up pass is real frame 0
            out = proc.step(img, first_frame_pred=True)
        put(out, first)
        while (fr := read()) is not None:
            put(proc.step(tensor(fr)), fr)

    for p, _, _ in encs:
        p.stdin.close()
    for p, tmp, final in encs:
        if p.wait() != 0:
            raise Fail("E_FFMPEG", p.stderr.read().decode(errors="replace"))
        runtime.finish(tmp, final)
    emit("progress", stage="encode", pct=100)
    return [final for _, _, final in encs]

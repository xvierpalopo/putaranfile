"""smart-rembg CLI. stdout = NDJSON events only; stderr = human logs. Exit: 0 ok, 1 runtime, 2 bad args/input,
3 missing model/deps (run `setup`), 130 cancelled. Runs one job and exits: never a daemon."""
import argparse
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
import traceback

from . import edge, hardware, models, runtime
from .runtime import Fail, emit

IS_MAC = sys.platform == "darwin"  # a module constant so tests can pretend to be elsewhere


def _cancel(*_):
    runtime.cleanup()
    emit("cancelled")
    os._exit(130)  # skip interpreter teardown: the worker thread may be inside a native call


def _in_thread(fn):
    """Run fn off the main thread so SIGINT/SIGTERM stay responsive during long native calls."""
    box = {}

    def target():
        try:
            box["r"] = fn()
        except BaseException as e:  # noqa: BLE001 - re-raised below on the main thread
            box["e"] = e

    t = threading.Thread(target=target, daemon=True)
    t.start()
    parent = os.getppid()
    while t.is_alive():
        t.join(0.2)
        if os.getppid() != parent:  # the app died: do not outlive it
            _cancel()
    if "e" in box:
        raise box["e"]
    return box.get("r")


def _need_input(path):
    if not os.path.isfile(path):
        raise Fail("E_INPUT", f"input not found: {path}", 2)


def _need_models(names):
    miss = models.missing(names)
    if miss:
        raise Fail("E_MODEL_MISSING", f"missing {', '.join(miss)}: run `smart-rembg setup`", 3)


def _photo(a):
    from . import photo

    _need_input(a.input)
    _need_models(models.PHOTO_MODELS)
    runtime.sweep(a.output)
    emit("start", job="photo", input=a.input, output=a.output)
    t0 = time.time()
    _in_thread(lambda: photo.run(a.input, a.output, a.edge_mode, a.device))
    emit("done", outputs=[a.output], elapsed_s=round(time.time() - t0, 1))


def _video(a):
    from . import video

    _need_input(a.input)
    _need_models(list(models.FILES))
    if not (models.VENDOR / "matanyone").is_dir():
        raise Fail("E_MODEL_MISSING", f"MatAnyone source missing at {models.VENDOR}", 3)
    second = "hevc-alpha" if IS_MAC else "webm-alpha"  # the lightweight transparent preset of each OS
    formats = ["prores4444", second] if a.format == "both" else [a.format]
    if a.format == "hevc-alpha" and not IS_MAC:
        raise Fail("E_INPUT", "hevc-alpha needs Apple's VideoToolbox: use webm-alpha or prores4444 on this OS", 2)
    runtime.sweep(a.output)
    emit("start", job="video", input=a.input, output=a.output)
    t0 = time.time()
    outs = _in_thread(lambda: video.run(a.input, a.output, formats, a.max_size, a.edge_mode, a.device))
    emit("done", outputs=outs, elapsed_s=round(time.time() - t0, 1))


def _doctor(a):
    """Profile-aware: `photo` needs no torch, no MatAnyone and no video encoders; `core` needs nothing from Python."""
    problems, info = [], {"profile": a.profile}
    mods = {"core": [], "photo": ["onnxruntime", "pymatting", "cv2", "PIL"],
            "full": ["onnxruntime", "torch", "pymatting", "cv2", "PIL", "omegaconf", "safetensors"]}[a.profile]
    for mod in mods:
        try:
            __import__(mod)
        except Exception as e:  # noqa: BLE001
            problems.append(f"python module {mod}: {e}")
    if "torch" in mods:
        try:
            import torch

            info["mps"] = bool(torch.backends.mps.is_available())
            info["cuda"] = bool(torch.cuda.is_available())
        except Exception:  # noqa: BLE001
            pass
    if "onnxruntime" in mods:
        try:
            import onnxruntime

            info["onnx_providers"] = onnxruntime.get_available_providers()
        except Exception:  # noqa: BLE001
            pass
    info["hardware"] = hardware.detect(a.device)
    problems += [f"model {n}" for n in models.missing(models.PROFILES[a.profile])]
    if a.profile == "full" and not (models.VENDOR / "matanyone").is_dir():
        problems.append("vendor/MatAnyone")
    if a.profile == "full":
        ff = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
        enc = subprocess.run([ff, "-hide_banner", "-encoders"], capture_output=True, text=True).stdout \
            if os.path.exists(ff) or shutil.which("ffmpeg") else ""
        # prores and the opaque H.264 preset work everywhere; the transparent lightweight one is OS-specific
        need = ["prores_ks", "hevc_videotoolbox"] if IS_MAC else ["prores_ks", "libvpx-vp9"]
        problems += [f"ffmpeg encoder {e}" for e in need if e not in enc]
        if "libx264" not in enc and "h264_videotoolbox" not in enc:
            problems.append("ffmpeg encoder libx264|h264_videotoolbox")
    emit("doctor", ok=not problems, missing=problems, info=info)
    return 0 if not problems else 3


def _setup(a):
    """The only command that downloads. `--profile`: core = nothing, photo = BiRefNet, full = + MatAnyone."""
    last = {}

    def progress(name, pct):
        if last.get(name) != pct:  # one event per percent, not per megabyte
            last[name] = pct
            emit("progress", stage="download", file=name, pct=pct)

    try:  # a copy in the app package or app data counts (exact size AND pinned SHA256): nothing is fetched twice
        models.ensure(models.PROFILES[a.profile], progress)
    except RuntimeError as e:
        raise Fail("E_MODEL_MISSING", str(e), 3)
    emit("done", outputs=[str(models.write_dir())], elapsed_s=0)


def _device_arg(p):
    p.add_argument("--device", choices=hardware.DEVICES, default="auto", help="auto/gpu = best accelerator found, cpu = never use a GPU")


def _profile_arg(p):
    p.add_argument("--profile", choices=list(models.PROFILES), default="full", help="core = no AI, photo = Remove BG for photos, full = + video")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="smart-rembg", description=__doc__)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("photo")
    p.add_argument("input")
    p.add_argument("-o", "--output", required=True, help="output .png (RGBA)")
    p.add_argument("--edge-mode", choices=edge.MODES, default="standar", help="how tight the cut-out is")
    _device_arg(p)
    p.set_defaults(fn=_photo)
    v = sub.add_parser("video", description="MatAnyone is S-Lab License 1.0: non-commercial use only.")
    v.add_argument("input")
    v.add_argument("-o", "--output", required=True, help="output stem; writes <stem>_prores4444.mov / <stem>_hevc_alpha.mov / <stem>_greenscreen.mp4")
    v.add_argument("--format", choices=["prores4444", "hevc-alpha", "webm-alpha", "mp4-greenscreen", "both"], default="both",
                   help="both = prores4444 + hevc-alpha (webm-alpha on Windows); hevc-alpha is macOS only")
    v.add_argument("--edge-mode", choices=edge.MODES, default="standar", help="how tight the cut-out is")
    v.add_argument("--max-size", type=int, default=720, help="model runs with min(w,h) <= N; alpha is upscaled back")
    _device_arg(v)
    v.set_defaults(fn=_video)
    d = sub.add_parser("doctor")
    _profile_arg(d)
    _device_arg(d)
    d.set_defaults(fn=_doctor)
    st = sub.add_parser("setup")
    _profile_arg(st)
    st.set_defaults(fn=_setup)
    sub.add_parser("detect-hardware", description="same as --detect-hardware").set_defaults(fn=lambda _: hardware.main([]))
    a = ap.parse_args(argv)

    runtime.claim_stdout()
    for s in runtime.cancel_signals():
        signal.signal(s, _cancel)
    try:
        return a.fn(a) or 0
    except Fail as f:
        runtime.cleanup()
        print(f"error: {f}", file=sys.stderr)
        emit("error", code=f.code, message=str(f))
        return f.exit_code
    except Exception as e:  # noqa: BLE001
        runtime.cleanup()
        traceback.print_exc()
        emit("error", code="E_RUNTIME", message=f"{type(e).__name__}: {e}")
        return 1

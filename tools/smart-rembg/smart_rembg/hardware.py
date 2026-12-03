"""Which machine is this, and which backend should each job use? Stdlib only on purpose: `--detect-hardware` runs under the
bare system Python before any venv exists, and must never import torch (the `photo` profile does not install it).

Vendors: apple | nvidia | amd | intel | cpu. `--device auto|gpu|cpu` overrides: cpu = never use a GPU; auto and gpu use the
best one found (gpu gets no speed heuristics, it just insists)."""
from __future__ import annotations

import json
import os
import platform
import shutil
import subprocess
import sys

DEVICES = ("auto", "gpu", "cpu")
# discrete first: a laptop with an Intel iGPU and an NVIDIA dGPU should use the NVIDIA one
_RANK = ("nvidia", "amd", "intel")
_H264 = {"nvidia": "h264_nvenc", "amd": "h264_amf", "intel": "h264_qsv"}
_KEYWORDS = (("nvidia", ("nvidia", "geforce", "quadro", "rtx ", "gtx ")), ("amd", ("amd", "radeon", "advanced micro")),
             ("intel", ("intel",)))
_VIRTUAL = ("microsoft basic", "remote display", "parsec", "virtual", "vmware", "hyper-v", "citrix")


def classify(name: str) -> str | None:
    """GPU name -> vendor, None for virtual/unknown adapters."""
    n = name.lower()
    if any(v in n for v in _VIRTUAL):
        return None
    return next((vendor for vendor, keys in _KEYWORDS if any(k in n for k in keys)), None)


def _out(cmd: list[str], timeout: int = 15) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def gpu_names(system: str) -> list[str]:
    if system == "windows":
        names = _out(["nvidia-smi", "--query-gpu=name", "--format=csv,noheader"]).splitlines() if shutil.which("nvidia-smi") else []
        ps = _out(["powershell", "-NoProfile", "-NonInteractive", "-Command",
                   "(Get-CimInstance Win32_VideoController).Name"]).splitlines()
        return [n.strip() for n in names + ps if n.strip()]
    if system == "linux":
        return [l.split(": ", 1)[-1] for l in _out(["lspci"]).splitlines() if "VGA" in l or "3D" in l]
    return []


def detect(device: str = "auto", *, system: str | None = None, machine: str | None = None, names: list[str] | None = None) -> dict:
    """The machine's GPU and the backend each job type should use. The keyword arguments exist for tests."""
    if device not in DEVICES:
        raise ValueError(f"device must be one of {DEVICES}")
    system = system or {"darwin": "macos", "win32": "windows"}.get(sys.platform, sys.platform)
    machine = (machine or platform.machine()).lower()
    if system == "macos":
        cpu = _out(["sysctl", "-n", "machdep.cpu.brand_string"]).strip() if names is None else ""
        gpus = [{"vendor": "apple", "name": cpu or "Apple Silicon"}] if machine in ("arm64", "aarch64") else []
    else:
        gpus = [{"vendor": v, "name": n} for n in (gpu_names(system) if names is None else names) if (v := classify(n))]
    gpus.sort(key=lambda g: _RANK.index(g["vendor"]) if g["vendor"] in _RANK else -1)
    best = gpus[0] if gpus else None
    accel = best is not None and device != "cpu"
    vendor = best["vendor"] if accel else "cpu"
    return {
        "os": system, "arch": machine, "vendor": vendor, "device": best["name"] if accel else platform.processor() or machine,
        "gpus": gpus, "override": device, "accel": accel,
        # photo: ONNX Runtime. Apple stays on CPU: CoreML's EP measured >20x slower for BiRefNet (docs/HANDOFF.md)
        "photo": {"nvidia": "cuda", "amd": "directml", "intel": "directml"}.get(vendor, "cpu"),
        # video matting (MatAnyone, PyTorch). AMD/Intel get the CPU wheel on purpose: torch-directml and ROCm-on-Windows are brittle
        "video": {"apple": "mps", "nvidia": "cuda"}.get(vendor, "cpu"),
        "encoder": _H264.get(vendor, "libx264"),
    }


def onnx_providers(hw: dict, available: list[str], env: dict | None = None) -> list[str]:
    """ONNX Runtime execution providers to try, best first, always ending in CPU."""
    env = os.environ if env is None else env
    prefer = {"nvidia": ["CUDAExecutionProvider", "DmlExecutionProvider"], "amd": ["DmlExecutionProvider"],
              "intel": ["DmlExecutionProvider"]}.get(hw["vendor"], [])
    if hw["vendor"] == "apple" and env.get("SMART_REMBG_EP") == "coreml":  # opt-in only
        prefer = ["CoreMLExecutionProvider"]
    return [p for p in prefer if p in available] + ["CPUExecutionProvider"]


def h264_options(encoder: str) -> list[str]:
    """ffmpeg output options for the opaque H.264 preset (mp4-greenscreen)."""
    q = {
        "libx264": ["-c:v", "libx264", "-preset", "medium", "-crf", "16", "-pix_fmt", "yuv420p"],
        "h264_nvenc": ["-c:v", "h264_nvenc", "-preset", "p5", "-rc", "vbr", "-cq", "19", "-b:v", "0", "-pix_fmt", "yuv420p"],
        "h264_amf": ["-c:v", "h264_amf", "-quality", "quality", "-rc", "cqp", "-qp_i", "18", "-qp_p", "20", "-pix_fmt", "yuv420p"],
        "h264_qsv": ["-c:v", "h264_qsv", "-preset", "slow", "-global_quality", "19", "-pix_fmt", "nv12"],
        "h264_videotoolbox": ["-c:v", "h264_videotoolbox", "-q:v", "75", "-pix_fmt", "yuv420p"],
    }[encoder]
    return q + ["-movflags", "+faststart"]


def pick_h264(hw: dict, ffmpeg: str, run=subprocess.run) -> str:
    """The hardware encoder for this GPU if ffmpeg lists it AND it really encodes a frame here (a build lists nvenc on machines
    without NVIDIA), else libx264, else Apple's VideoToolbox. `run` is injectable for tests."""
    listed = run([ffmpeg, "-hide_banner", "-encoders"], capture_output=True, text=True).stdout
    want = _H264.get(hw["vendor"]) if hw["accel"] else None
    if want and f" {want} " in listed:
        probe = run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=256x256:d=0.1", "-frames:v", "1",
                     "-c:v", want, "-f", "null", "-"], capture_output=True, text=True)
        if probe.returncode == 0:
            return want
    return "libx264" if " libx264 " in listed else "h264_videotoolbox"


def main(argv: list[str]) -> int:
    device = argv[argv.index("--device") + 1] if "--device" in argv and argv.index("--device") + 1 < len(argv) else "auto"
    if device not in DEVICES:
        print(f"error: --device must be one of {', '.join(DEVICES)}", file=sys.stderr)
        return 2
    print(json.dumps(detect(device)))
    return 0

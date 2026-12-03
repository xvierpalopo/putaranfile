"""Model files. Jobs never download; only `setup` does (resumable: this network is slow and flaky)."""
import hashlib
import os
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODELS = Path(os.environ.get("SMART_REMBG_MODELS", ROOT / "models"))
VENDOR = ROOT / "vendor" / "MatAnyone"

# relative path under MODELS -> (url, exact size in bytes). HuggingFace is ~25x faster than GitHub releases here.
# BiRefNet general ONNX: onnx-community export, byte-identical size to rembg's `BiRefNet-general-epoch_244.onnx`.
HF = "https://huggingface.co"
FILES = {
    "BiRefNet-general.onnx": (f"{HF}/onnx-community/BiRefNet-ONNX/resolve/main/onnx/model.onnx", 972_666_916),
    "matanyone/model.safetensors": (f"{HF}/PeiqingYang/MatAnyone/resolve/main/model.safetensors", 141_199_924),
    "matanyone/config.json": (f"{HF}/PeiqingYang/MatAnyone/resolve/main/config.json", 2_898),
}
BIREFNET = MODELS / "BiRefNet-general.onnx"
MATANYONE_DIR = MODELS / "matanyone"  # HF-format dir: InferenceCore() loads it via from_pretrained
PHOTO_MODELS = ["BiRefNet-general.onnx"]
PROFILES = {"core": [], "photo": PHOTO_MODELS, "full": list(FILES)}  # what `setup --profile` downloads (core = no AI at all)


def missing(names=FILES) -> list[str]:
    return [n for n in names if not (MODELS / n).exists() or (MODELS / n).stat().st_size != FILES[n][1]]


def download(name: str, progress) -> None:
    url, size = FILES[name]
    final = MODELS / name
    final.parent.mkdir(parents=True, exist_ok=True)  # `.part` is renamed on success, so no temp file outlives a finished download
    tmp = final.with_name(final.name + ".part")
    have = tmp.stat().st_size if tmp.exists() else 0
    req = urllib.request.Request(url, headers={"Range": f"bytes={have}-"} if have else {})
    h = hashlib.sha256()
    with urllib.request.urlopen(req, timeout=60) as r:
        if have and r.status != 206:  # server ignored Range: start over
            have = 0
        mode = "ab" if have else "wb"
        if have:
            h.update(tmp.read_bytes())  # shortcut: re-hash the partial file, fine up to ~1 GB
        done = have
        with open(tmp, mode) as f:
            while chunk := r.read(1 << 20):
                f.write(chunk)
                h.update(chunk)
                done += len(chunk)
                progress(name, int(100 * done / size))
    if done != size:
        raise RuntimeError(f"{name}: got {done} bytes, expected {size} (re-run setup to resume)")
    os.replace(tmp, final)
    # shortcut: trust-on-first-use checksum (no upstream hash verified); pin an upstream hash when one is published
    with open(MODELS / "SHA256SUMS", "a") as f:
        f.write(f"{h.hexdigest()}  {name}\n")

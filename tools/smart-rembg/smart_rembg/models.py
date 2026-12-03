"""Model files. Jobs never download; only `setup` does (resumable: this network is slow and flaky).

Where a model is looked for (first directory that holds the whole file group at its EXACT size wins, so a copy that already exists is
never downloaded or copied again):
  1. `SMART_REMBG_MODELS`  explicit override (tests); when set it is the ONLY directory.
  2. bundled   `$PUTARANFILE_BUNDLED/smart-rembg/models`  inside the app package (read-only).
  3. app data  `$PUTARANFILE_HOME/smart-rembg/models`      what v0.2.0 and `setup` installed; the only place `setup` writes.
  4. checkout  `<scripts>/models`                          running from a source checkout.
`setup` also adopts rembg's `~/.u2net/BiRefNet-general*.onnx` when its SHA256 matches (hard link, copy as a last resort)."""
import hashlib
import os
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HF = "https://huggingface.co"
# relative path under a models dir -> (url, exact size in bytes). HuggingFace is ~25x faster than GitHub releases here.
# BiRefNet general ONNX: onnx-community export, byte-identical size to rembg's `BiRefNet-general-epoch_244.onnx`.
FILES = {
    "BiRefNet-general.onnx": (f"{HF}/onnx-community/BiRefNet-ONNX/resolve/main/onnx/model.onnx", 972_666_916),
    "matanyone/model.safetensors": (f"{HF}/PeiqingYang/MatAnyone/resolve/main/model.safetensors", 141_199_924),
    "matanyone/config.json": (f"{HF}/PeiqingYang/MatAnyone/resolve/main/config.json", 2_898),
}
# Pinned: `download` and the u2net adoption refuse anything else (measured on the files M1-M6 shipped with).
SHA256 = {
    "BiRefNet-general.onnx": "58f621f00f5d756097615970a88a791584600dcf7c45b18a0a6267535a1ebd3c",
    "matanyone/model.safetensors": "07f2a00683e6aec3d62f1cb0b13b7bbe45622d06355443f2861767074a6ec7b1",
    "matanyone/config.json": "99160532e1f9ce3ca41b89d59949aebaa902ffbb67f30b23caff642201e6f32b",
}
PHOTO_MODELS = ["BiRefNet-general.onnx"]
PROFILES = {"core": [], "photo": PHOTO_MODELS, "full": list(FILES)}  # what `setup --profile` downloads (core = no AI at all)
U2NET_NAMES = ("BiRefNet-general-epoch_244.onnx", "BiRefNet-general.onnx")  # rembg's name, then ours


def _env(env=None):
    return os.environ if env is None else env


def search_dirs(env=None) -> list[Path]:
    e = _env(env)
    if e.get("SMART_REMBG_MODELS"):
        return [Path(e["SMART_REMBG_MODELS"])]
    dirs = [Path(e[k]) / "smart-rembg" / "models" for k in ("PUTARANFILE_BUNDLED", "PUTARANFILE_HOME") if e.get(k)]
    return dirs + [ROOT / "models"]


def write_dir(env=None) -> Path:
    """The only place `setup` writes to: the override, else the app-data models dir, else the checkout's."""
    e = _env(env)
    if e.get("SMART_REMBG_MODELS"):
        return Path(e["SMART_REMBG_MODELS"])
    return Path(e["PUTARANFILE_HOME"]) / "smart-rembg" / "models" if e.get("PUTARANFILE_HOME") else ROOT / "models"


def _ok(d: Path, name: str) -> bool:
    f = d / name
    return f.is_file() and f.stat().st_size == FILES[name][1]


def _group(name: str) -> list[str]:
    """Files that must sit in one directory (`from_pretrained` reads config.json next to the weights)."""
    return [n for n in FILES if os.path.dirname(n) == os.path.dirname(name)]


def locate(name: str, env=None) -> Path | None:
    return next((d / name for d in search_dirs(env) if all(_ok(d, n) for n in _group(name))), None)


def missing(names=FILES, env=None) -> list[str]:
    return [n for n in names if locate(n, env) is None]


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def adopt_u2net(name: str, env=None, home: Path | None = None) -> Path | None:
    """A model the user already has under `~/.u2net` (rembg): used instead of a 972 MB download, but only after the full SHA256 matched.
    Hard-linked into the models dir so no second copy takes disk; copied when the link is impossible (other volume)."""
    if name not in PHOTO_MODELS:
        return None
    dst = write_dir(env) / name
    for src in ((home or Path.home()) / ".u2net" / n for n in U2NET_NAMES):
        if not src.is_file() or src.stat().st_size != FILES[name][1] or sha256_of(src) != SHA256[name]:
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        tmp = dst.with_name(dst.name + ".part")
        tmp.unlink(missing_ok=True)
        try:
            os.link(src, tmp)
        except OSError:
            import shutil

            shutil.copyfile(src, tmp)
        os.replace(tmp, dst)
        return dst
    return None


def download(name: str, progress, env=None) -> None:
    url, size = FILES[name]
    final = write_dir(env) / name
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
    if h.hexdigest() != SHA256[name]:
        tmp.unlink(missing_ok=True)  # a wrong file must not be resumed or kept
        raise RuntimeError(f"{name}: SHA256 does not match the pinned value; download discarded, run setup again")
    os.replace(tmp, final)


def ensure(names, progress, env=None, home: Path | None = None) -> None:
    """Make every model in `names` present, never fetching what a layer already has: the copy that would be USED (the first layer holding the whole group at its
    exact size) must also match the pinned SHA256. A bad copy in app data is replaced; a bad one in the app package cannot be (read-only): reinstall the app."""
    for n in names:
        group = [g for g in _group(n)]
        have = locate(n, env)
        if have is not None:
            if all(sha256_of(have.parent / os.path.basename(g)) == SHA256[g] for g in group):
                continue
            if write_dir(env) not in have.parents and have.parent != write_dir(env) / os.path.dirname(n):
                raise RuntimeError(f"{n}: the copy at {have} does not match the pinned SHA256; reinstall the app")
            for g in group:
                (write_dir(env) / g).unlink(missing_ok=True)  # a wrong file in app data: gone, fetched again below
        if adopt_u2net(n, env, home):
            continue
        for g in group:
            if locate(g, env) is None:
                download(g, progress, env)


BIREFNET = locate("BiRefNet-general.onnx") or write_dir() / "BiRefNet-general.onnx"
MATANYONE_DIR = (locate("matanyone/model.safetensors") or write_dir() / "matanyone" / "model.safetensors").parent  # HF-format dir for from_pretrained
MODELS = write_dir()


def _vendor() -> Path:
    e = os.environ
    dirs = [Path(e[k]) / "smart-rembg" / "vendor" / "MatAnyone" for k in ("PUTARANFILE_BUNDLED", "PUTARANFILE_HOME") if e.get(k)]
    dirs.append(ROOT / "vendor" / "MatAnyone")
    return next((d for d in dirs if (d / "matanyone").is_dir()), dirs[-1])


VENDOR = _vendor()  # the MatAnyone source checkout: bundled, else app data, else the checkout's

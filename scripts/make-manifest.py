"""Writes <bundled>/manifest.json: size + SHA256 of the big, identifiable files the app package carries. The app compares what a v0.2.0
install left in app data against it (same path, size and SHA256 = a duplicate it may offer to clean). Run with the bundled Python:
    python3.12 -I make-manifest.py <bundled-dir> <standard|full> <version>"""
import hashlib
import json
import os
import sys

root, variant, version = sys.argv[1:4]
exe = ".exe" if os.name == "nt" else ""
wanted = ["smart-rembg/models/BiRefNet-general.onnx", "smart-rembg/models/matanyone/model.safetensors", "smart-rembg/models/matanyone/config.json",
          f"bin/ffmpeg{exe}", f"bin/ffprobe{exe}",
          "filee/Filee.app/Contents/MacOS/filee-cli" if os.name != "nt" else "filee/filee-cli.exe"]


def tree_digest(d: str) -> str:
    """SHA256 of the sorted lines `relative/path|size` of every regular file under d (links skipped): says "the same release" without hashing 300 MB.
    Not counted: `filee.portable` and `data/`, which only a portable (v0.2.0) install has. The app computes it the same way (DonutCore `Storage.treeDigest`,
    C# `Storage.TreeDigest`)."""
    lines = []
    for dp, _, fn in os.walk(d):
        for f in fn:
            p = os.path.join(dp, f)
            rel = os.path.relpath(p, d).replace(os.sep, "/")
            if not os.path.islink(p) and rel != "filee.portable" and not rel.startswith("data/"):
                lines.append(f"{rel}|{os.path.getsize(p)}\n")
    return hashlib.sha256("".join(sorted(lines)).encode()).hexdigest()


files = {}
for rel in wanted:
    p = os.path.join(root, *rel.split("/"))
    if not os.path.isfile(p):
        continue
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    files[rel] = {"bytes": os.path.getsize(p), "sha256": h.hexdigest()}
with open(os.path.join(root, "manifest.json"), "w") as f:
    json.dump({"variant": variant, "version": version, "files": files, "trees": {"filee": tree_digest(os.path.join(root, "filee"))}}, f, indent=1, sort_keys=True)
print(f"manifest: {variant} {version}, {len(files)} files")

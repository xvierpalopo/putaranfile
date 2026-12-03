# Third-party notices

PutaranFile's own code is MIT (see `LICENSE`). It uses the components below. **None of them is committed to this repository.** The release
downloads (v0.3.0 and later) carry them inside the `.dmg` / `.zip` in a `bundled` folder (Python, ffmpeg, filee, the BiRefNet model; the *Full* downloads also PyTorch,
MatAnyone and its weights), put there by the release workflow from their official sources, each file checked against a pinned SHA256, none modified. What a release does **not**
carry (for example the Video module of the Standard download) First-Run Setup downloads onto your computer from the official sources. Each component keeps its own licence.

| Component | Licence | What it does here | How it gets to your computer |
|---|---|---|---|
| [Filee](https://github.com/KnifeLemon/Filee) (KnifeLemon) | MIT | `filee` CLI: file conversion (Donut slices, Merge PDF, Extract, image/PDF compression). Used as is, never modified. | Official release `Filee-2.5.0-osx-arm64.tar.gz` (macOS) or `Filee-2.5.0-win-Portable.zip` (Windows x64), SHA256 pinned and checked before anything is unpacked: inside the release downloads, or fetched by Setup in a developer build |
| [BiRefNet](https://github.com/ZhengPeng7/BiRefNet) (Zheng Peng et al.), ONNX export by [onnx-community](https://huggingface.co/onnx-community/BiRefNet-ONNX) | MIT | Finds the subject (Remove BG, photo and first video frame) | Model file `model.onnx` (SHA256 pinned): inside the release downloads, or fetched by `smart-rembg setup` (an existing identical copy under `~/.u2net` is reused) |
| [PyMatting](https://github.com/pymatting/pymatting) (Thomas Germer et al.) | MIT | Colour decontamination of the cut-out edge (no white halo) | PyPI, via `requirements.lock.txt` |
| [FFmpeg](https://ffmpeg.org) static builds: macOS arm64 `9.1` from [Martin Riedl](https://ffmpeg.martin-riedl.de) (`--enable-gpl --enable-version3`; build script and versions at that site), Windows x64 `9.1` *essentials* from [Gyan Doshi](https://www.gyan.dev/ffmpeg/builds/) (GPL v3; mirrored at github.com/GyanD/codexffmpeg) | GPL-3.0-or-later as built (they enable x264, x265 and other GPL parts); FFmpeg's own source is LGPL-2.1+/GPL | Video/audio compression, 720p, video encoding, and what `filee` uses to convert audio and video. Run as a separate program (never linked into PutaranFile), unmodified, `ffmpeg` and `ffprobe` only. Source code for these exact builds: ffmpeg.org (`ffmpeg-9.1`) and the builders' pages above. | Inside the release downloads (`bundled/bin`), SHA256 pinned. If one is on your PATH or in app data (Homebrew, winget) the bundled one is still preferred. |
| [MatAnyone](https://github.com/pq-yang/MatAnyone) (Peiqing Yang, S-Lab, Nanyang Technological University) and its weights | **S-Lab License 1.0: non-commercial use only** | Video matting (Remove BG on video) | Source at a pinned commit (the 58 files of the `matanyone` package + its `LICENSE`) and the weights from Hugging Face, SHA256 pinned: inside the **Full** downloads, or downloaded by the app when you add the Video module to the Standard one. |
| ONNX Runtime (`onnxruntime`, `onnxruntime-directml`, `onnxruntime-gpu`: exactly one per install) | MIT | Runs BiRefNet (CPU, DirectML on Windows GPUs, CUDA on NVIDIA with the `full` profile) | PyPI |
| Microsoft DirectML (`DirectML.dll`, inside the `onnxruntime-directml` wheel; Windows only) | Microsoft's redistributable terms, shipped by the wheel; not modified | GPU acceleration of BiRefNet on AMD, Intel and (for the `photo` profile) NVIDIA | Inside the Windows release zips (part of the `onnxruntime-directml` package) |
| PyTorch (+ torchvision) | BSD-3-Clause. The CUDA wheel (NVIDIA only) bundles NVIDIA CUDA/cuDNN libraries under NVIDIA's own licence terms | Runs MatAnyone (Apple GPU through MPS, CUDA on NVIDIA, CPU wheel otherwise) | PyPI (macOS, CPU wheel) or download.pytorch.org (Windows wheels) |
| OpenCV (headless), NumPy, SciPy | Apache-2.0, BSD-3-Clause | Image maths | PyPI |
| Pillow, Numba / llvmlite, safetensors, OmegaConf, einops, huggingface_hub and the other pinned packages | HPND, BSD, Apache-2.0, MIT (each project's own terms) | Python runtime of the AI engine | PyPI, exact versions in `tools/smart-rembg/requirements.photo.lock.txt` and `requirements.video.lock.txt` |
| Python 3.12 as built by [python-build-standalone](https://github.com/astral-sh/python-build-standalone) (Astral; release `20261201`, CPython 3.12.16, `install_only_stripped`) | PSF License for CPython; python-build-standalone's own build scripts are MPL-2.0; the libraries it links statically (OpenSSL, SQLite, zlib, xz, libffi, ncurses/libedit and others) keep their own permissive licences, listed in the project's documentation | Interpreter of the AI engine, with the pinned Python packages above installed into it. The release workflow trims tests, docs, headers and bytecode; the interpreter is unmodified. | Inside the release downloads (`bundled/python`), SHA256 pinned. A developer build uses a Python 3.12 you install yourself. |
| .NET 8 runtime and WPF (inside `PutaranFile.exe`, Windows only) | MIT | Runtime of the Windows app (self-contained, not trimmed) | Part of the Windows `.zip` |
| libvpx / Opus (inside the bundled ffmpeg builds) | BSD-3-Clause / BSD-3-Clause | `webm-alpha` output (VP9 with alpha, Opus audio) | Inside the bundled ffmpeg |
| NVIDIA CUDA runtime and cuDNN (inside the PyTorch CUDA wheel; NVIDIA GPUs only) | NVIDIA's own licence terms | GPU acceleration of MatAnyone, and of BiRefNet in the `full` profile | download.pytorch.org (`cu126` wheel), only when an NVIDIA GPU is detected |

## What the MatAnyone licence means for you

- **Remove BG on photos** uses BiRefNet and PyMatting only (both MIT).
- **Remove BG on video** uses MatAnyone. Its licence (S-Lab License 1.0) allows redistribution and use **for non-commercial
  purposes only**. Personal projects, study and research are fine; selling the output of that feature, or bundling it into a
  commercial product or service, is not. For commercial work, do not use the video feature, or obtain a licence from the
  MatAnyone authors.
- **The Full downloads (`PutaranFile-macOS-arm64-Full.dmg`, `PutaranFile-Windows-x64-Full.zip`) redistribute MatAnyone's source and weights**, unmodified, under that
  same non-commercial licence: its `LICENSE` file sits in `bundled/smart-rembg/vendor/MatAnyone/`. The Standard downloads and this repository contain no MatAnyone
  source or weights; the app fetches them directly from the authors' repository and Hugging Face page when you add the Video module.

No warranty of any kind; see each upstream project for its full licence text.

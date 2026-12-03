# Third-party notices

PutaranFile's own code is MIT (see `LICENSE`). It uses the components below. **None of them is committed to this repository or
placed inside the `.dmg` or the Windows `.zip`**: First-Run Setup downloads them onto your computer, from their official sources, and each keeps its own licence.

| Component | Licence | What it does here | How it gets to your computer |
|---|---|---|---|
| [Filee](https://github.com/KnifeLemon/Filee) (KnifeLemon) | MIT | `filee` CLI: file conversion (Donut slices, Merge PDF, Extract, image/PDF compression). Used as is, never modified. | Official release `Filee-2.5.0-osx-arm64.tar.gz` (macOS) or `Filee-2.5.0-win-Portable.zip` (Windows x64), SHA256 pinned in the code and checked before anything is unpacked |
| [BiRefNet](https://github.com/ZhengPeng7/BiRefNet) (Zheng Peng et al.), ONNX export by [onnx-community](https://huggingface.co/onnx-community/BiRefNet-ONNX) | MIT | Finds the subject (Remove BG, photo and first video frame) | Model file, downloaded by `smart-rembg setup` |
| [PyMatting](https://github.com/pymatting/pymatting) (Thomas Germer et al.) | MIT | Colour decontamination of the cut-out edge (no white halo) | PyPI, via `requirements.lock.txt` |
| [FFmpeg](https://ffmpeg.org) | LGPL-2.1+ or GPL-2+/GPL-3, depending on the build (Homebrew's and Gyan's Windows builds enable GPL parts such as x264) | Video/audio compression, 720p, video encoding. Run as a separate program, not linked, not shipped. | **You** install it (`brew install ffmpeg` on macOS, `winget install Gyan.FFmpeg` on Windows) |
| [MatAnyone](https://github.com/pq-yang/MatAnyone) (Peiqing Yang, S-Lab, Nanyang Technological University) and its weights | **S-Lab License 1.0: non-commercial use only** | Video matting (Remove BG on video) | Source at a pinned commit and weights, downloaded on your Mac. Not redistributed here. |
| ONNX Runtime (`onnxruntime`, `onnxruntime-directml`, `onnxruntime-gpu`: exactly one per install) | MIT | Runs BiRefNet (CPU, DirectML on Windows GPUs, CUDA on NVIDIA with the `full` profile) | PyPI |
| Microsoft DirectML (`DirectML.dll`, inside the `onnxruntime-directml` wheel; Windows only) | Microsoft's redistributable terms, shipped by the wheel; not modified | GPU acceleration of BiRefNet on AMD, Intel and (for the `photo` profile) NVIDIA | PyPI, inside `onnxruntime-directml` |
| PyTorch (+ torchvision) | BSD-3-Clause. The CUDA wheel (NVIDIA only) bundles NVIDIA CUDA/cuDNN libraries under NVIDIA's own licence terms | Runs MatAnyone (Apple GPU through MPS, CUDA on NVIDIA, CPU wheel otherwise) | PyPI (macOS, CPU wheel) or download.pytorch.org (Windows wheels) |
| OpenCV (headless), NumPy, SciPy | Apache-2.0, BSD-3-Clause | Image maths | PyPI |
| Pillow, Numba / llvmlite, safetensors, OmegaConf, einops, huggingface_hub and the other pinned packages | HPND, BSD, Apache-2.0, MIT (each project's own terms) | Python runtime of the AI engine | PyPI, exact versions in `tools/smart-rembg/requirements.photo.lock.txt` and `requirements.video.lock.txt` |
| Python 3.12 | PSF License | Interpreter of the AI engine | **You** install it (`brew install python@3.12`, or `winget install Python.Python.3.12` on Windows) |
| .NET 8 runtime and WPF (inside `PutaranFile.exe`, Windows only) | MIT | Runtime of the Windows app (self-contained, not trimmed) | Part of the Windows `.zip` |
| libvpx / Opus (inside your ffmpeg build) | BSD-3-Clause / BSD-3-Clause | `webm-alpha` output (VP9 with alpha, Opus audio) | **You** install ffmpeg (`winget install Gyan.FFmpeg`) |
| NVIDIA CUDA runtime and cuDNN (inside the PyTorch CUDA wheel; NVIDIA GPUs only) | NVIDIA's own licence terms | GPU acceleration of MatAnyone, and of BiRefNet in the `full` profile | download.pytorch.org (`cu126` wheel), only when an NVIDIA GPU is detected |

## What the MatAnyone licence means for you

- **Remove BG on photos** uses BiRefNet and PyMatting only (both MIT).
- **Remove BG on video** uses MatAnyone. Its licence (S-Lab License 1.0) allows redistribution and use **for non-commercial
  purposes only**. Personal projects, study and research are fine; selling the output of that feature, or bundling it into a
  commercial product or service, is not. For commercial work, do not use the video feature, or obtain a licence from the
  MatAnyone authors.
- PutaranFile does not ship MatAnyone: the `.dmg`, the Windows `.zip` and this repository contain no MatAnyone source or weights. Setup fetches them
  directly from the authors' repository and Hugging Face page, and the licence text travels with the source it downloads.

No warranty of any kind; see each upstream project for its full licence text.

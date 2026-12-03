# PutaranFile

**Seret file sambil menahan ⌥ (Mac) atau Ctrl (Windows): pilih aksinya di donat kaca di kursor.** Konversi format, kompres cerdas, dan hapus latar foto & video kualitas studio, semuanya offline di komputer Anda, 0% CPU saat diam.

<p>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest/download/PutaranFile-macOS-arm64.dmg"><img alt="Download untuk macOS (Apple Silicon, .dmg)" src="https://img.shields.io/badge/%E2%AC%87%20Download-macOS%20Apple%20Silicon%20.dmg-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest/download/PutaranFile-Windows-x64-Portable.zip"><img alt="Download untuk Windows x64 (Preview, .zip)" src="https://img.shields.io/badge/%E2%AC%87%20Download-Windows%20x64%20Preview%20.zip-0078D4?style=for-the-badge&logo=windows&logoColor=white"></a>
</p>

<sub>Checksum SHA-256 untuk keduanya ada di `SHA256SUMS.txt` pada [halaman rilis](https://github.com/xvierpalopo/putaranfile/releases/latest). Rilis ini tidak ditandatangani (lihat panduan Gatekeeper dan SmartScreen di bawah).</sub>

## Pilih paket, hemat disk

Setelah dibuka, layar **Quick Setup** menanyakan apa yang mau dipasang. Ukuran di bawah adalah yang benar-benar terpakai di disk (macOS diukur dari nol; Windows diukur di mesin CI tanpa GPU, jadi paket CUDA NVIDIA lebih besar).

| Paket | Isi | macOS | Windows (CPU) |
|---|---|---|---|
| **Konversi saja** | filee + ffmpeg. Tanpa Python, tanpa AI. | ±0,3 GB | WIN_CORE |
| **+ Remove BG Foto** | + venv Python minimal, ONNX Runtime, BiRefNet. **Tanpa PyTorch.** | ±1,8 GB | WIN_PHOTO |
| **+ Foto & Video** | + PyTorch (wheel CPU; CUDA hanya bila ada NVIDIA) + MatAnyone | ±2,5 GB | WIN_FULL |

Menu **Pengaturan → Penyimpanan** menampilkan pemakaian per bagian dan menghapus modul Video atau seluruh AI kapan saja. pip dijalankan dengan `--no-cache-dir`; unduhan sementara dihapus setelah selesai.

## GPU yang didukung (deteksi otomatis, bisa dipaksa ke CPU)

| Perangkat | Foto (BiRefNet) | Video (MatAnyone) | Encoder video |
|---|---|---|---|
| **Apple Silicon** | CPU ONNX (terukur jauh lebih cepat dari CoreML) | GPU lewat MPS | VideoToolbox / x264 |
| **NVIDIA** (Windows) | CUDA (paket Foto: DirectML, tanpa CUDA toolkit) | PyTorch CUDA | NVENC |
| **AMD** (Windows) | DirectML, cadangan otomatis ke CPU | PyTorch CPU (sengaja: torch-directml dan ROCm Windows rapuh dan besar) | AMF |
| **Intel** (Windows) | DirectML, cadangan otomatis ke CPU | PyTorch CPU | Quick Sync |
| **CPU saja** | ONNX CPU | PyTorch CPU | x264 |

Keluaran video transparan: **HEVC Alpha** (macOS), **WebM VP9 Alpha** (Windows), **ProRes 4444**, atau **MP4 H.264 green screen** (`#00FF00`).

## Fitur

- **Liquid Glass Donut** — muncul di kursor saat ⌥ (Mac) / Ctrl (Windows) + seret file ke irisan lingkarannya duar selesai.
- **Format kontekstual pintar** — irisan menyesuaikan jenis file (foto, video, PDF, dokumen, tabel, audio, arsip). Format yang sering Anda pilih naik ke sisi depan; Tab atau scroll membalik ke sisi lain.
- **Kompres 3 tingkat** (Ringan / Seimbang / Kuat) untuk foto, video, audio, dan PDF.
- **Remove BG foto & video, offline** — BiRefNet + dekontaminasi warna, tepi bersih tanpa halo putih. Video keluar sebagai HEVC Alpha, ProRes 4444, atau MP4 green screen.
- **Merge PDF, Kompres ZIP, Extract arsip, 720p.**
- **0,0% CPU saat diam** — tidak ada daemon; proses AI hanya hidup selama pekerjaan berjalan, dan batal berarti berhenti seketika.
- Klik kanan di Finder (Quick Action) atau di Explorer (menu **Remove BG Pro (PutaranFile)**, tanpa hak admin): **Remove BG Pro**.

## Pasang di macOS

Butuh macOS 14+ dan Mac Apple Silicon.

1. Unduh `.dmg`, buka, lalu seret **PutaranFile** ke **Applications**.
2. Rilis ini ad-hoc *unsigned* (belum ternotarisasi Apple), jadi macOS menahannya saat pertama dibuka. Pilih salah satu:
   ```sh
   xattr -cr /Applications/PutaranFile.app
   ```
   atau buka **Pengaturan Sistem → Privacy & Security**, gulir ke bawah, lalu **Open Anyway**.
3. Buka PutaranFile (ikon ⊚ muncul di menu bar). Beri izin **Accessibility** bila diminta agar Tab/Esc bekerja di luar Donut.
4. Di Popover, kartu **Siapkan PutaranFile** menampilkan apa yang kurang. Tekan **Siapkan Engine**: app mengunduh `filee` (diverifikasi SHA256), mesin AI (venv Python), dan model (±2 GB total, ada progress dan tombol Batal; bisa dilanjutkan). Butuh `ffmpeg` dan Python 3.12? Kartu itu memberi perintah satu klik untuk disalin:
   ```sh
   brew install ffmpeg python@3.12
   ```
   Alternatif lewat Terminal: `/Applications/PutaranFile.app/Contents/MacOS/PutaranFile --doctor` (cek) atau `--setup` (pasang).

### Quick Action Finder (opsional)

Buka `Install Quick Action.command` dari dalam `.dmg`, lalu aktifkan **Remove BG Pro** di **Pengaturan Sistem → Extensions → Finder** (atau klik kanan file → *Quick Actions → Customize…*). Setelah itu: klik kanan foto/video → **Quick Actions → Remove BG Pro**. Cabut dengan `scripts/install-quick-action.sh --uninstall`.

Semua data kerja ada di `~/Library/Application Support/PutaranFile/`; menghapus folder itu dan app sudah cukup untuk membersihkan semuanya.

## Pasang di Windows (Preview)

Butuh Windows 10 (1809+) atau 11, x64.

1. Unduh `PutaranFile-Windows-x64-Portable.zip`, ekstrak ke folder mana saja, lalu jalankan `PutaranFile.exe` (ikon ⊚ di area notifikasi, mungkin di balik panah ^).
2. **SmartScreen:** rilis ini tidak ditandatangani, jadi Windows bisa menampilkan "Windows protected your PC". Cocokkan SHA-256 zip dengan `SHA256SUMS.txt`, lalu **More info → Run anyway**. Atau klik kanan zip → **Properties → Unblock** sebelum diekstrak.
3. Quick Setup menampilkan GPU yang terdeteksi dan paket yang disarankan. Paket Foto dan Video butuh Python 3.12 dan ffmpeg; kartunya memberi perintah untuk disalin:
   ```powershell
   winget install -e --id Python.Python.3.12 ; winget install -e --id Gyan.FFmpeg
   ```
4. Tahan **Ctrl** sambil menyeret file dari Explorer: donat muncul di kursor. **Tab** atau roda mouse membalik sisi, **Esc** membatalkan.
5. Opsional: **Pengaturan → Pasang ke Menu** (atau `scripts\install-context-menu.ps1`) menambah klik kanan **Remove BG Pro (PutaranFile)** untuk foto dan video. Di Windows 11 ada di "Show more options".

Semua data kerja ada di `%LOCALAPPDATA%\PutaranFile`. Ini build **Preview**: dibuat dan diuji di CI Windows, tetapi belum dicoba di banyak PC.

## Catatan lisensi

PutaranFile berlisensi **MIT**. Ia memakai komponen lain yang diunduh ke Mac Anda, bukan dibundel: Filee (MIT), BiRefNet (MIT), PyMatting (MIT), FFmpeg (LGPL/GPL, Anda pasang sendiri), dan **MatAnyone (S-Lab License 1.0 — hanya non-komersial)**. **Remove BG video memakai MatAnyone, jadi fitur itu hanya untuk pemakaian non-komersial**; Remove BG foto tidak. Rincian di [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Bangun dari sumber

macOS: hanya butuh Command Line Tools (tanpa Xcode). Windows: .NET 8 SDK (`dotnet test windows/PutaranFile.Windows.sln`).

```sh
swift build -c release                 # biner
swift test                             # tes unit (tes yang butuh model/filee dilewati bila tidak ada)
scripts/bundle.sh                      # dist/PutaranFile.app
scripts/make-dmg.sh                    # dist/PutaranFile-macOS-arm64.dmg
```

```
Package.swift  Sources/  Tests/       # app macOS (Swift Package: DonutCore + PutaranFile)
tools/smart-rembg/                     # sidecar Python (skrip, tes); venv, model, vendor dipasang oleh Setup
scripts/                               # bundle.sh, make-dmg.sh, install-quick-action.sh
docs/                                  # PLAN, GLOSSARY, HANDOFF
windows/                               # app Windows: PutaranFile.Core (+ Tests) dan PutaranFile.App (WPF), .NET 8
```

Rilis dibuat otomatis oleh GitHub Actions saat tag `v*.*.*` didorong (`.github/workflows/release.yml`).

---

## English summary

**PutaranFile** is a macOS menu-bar app and a Windows tray app (preview): hold **⌥ (Mac) / Ctrl (Windows) and drag a file** to get a glass "Donut" at your cursor with context-aware actions: convert formats, compress (3 levels), merge PDFs, and **offline AI background removal for photos and video** (no white halo; HEVC-alpha / ProRes 4444 / green-screen MP4). Idle CPU is 0.0%.

- **Download:** [latest release](https://github.com/xvierpalopo/putaranfile/releases/latest) → `PutaranFile-macOS-arm64.dmg` (macOS 14+, Apple Silicon) or `PutaranFile-Windows-x64-Portable.zip` (Windows 10/11 x64, preview, unsigned: SmartScreen → More info → Run anyway after checking `SHA256SUMS.txt`).
- **First open:** the build is ad-hoc signed, not notarized. Run `xattr -cr /Applications/PutaranFile.app`, or *System Settings → Privacy & Security → Open Anyway*.
- **Quick Setup:** pick an engine profile (convert only / + photo background removal / + video; GPU auto-detected: Apple, NVIDIA, AMD, Intel or CPU) and press **Simpan & Siapkan Engine**.
- **First-Run Setup:** press **Siapkan Engine** in the popover. It downloads `filee` (SHA256-verified), the Python engine and the AI models (~2 GB, with progress and Cancel). It also tells you how to install `ffmpeg` and Python 3.12 with Homebrew (`brew install ffmpeg python@3.12`).
- **Licences:** MIT for this code. **Video background removal uses MatAnyone (S-Lab License 1.0), non-commercial only.** See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

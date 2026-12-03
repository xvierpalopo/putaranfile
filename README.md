# PutaranFile

**Seret file sambil menahan ⌥ — pilih aksinya di sebuah donat kaca di kursor.** Konversi format, kompres, gabung PDF, dan hapus latar foto & video, semuanya offline di Mac Anda.

<p>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Download untuk macOS (Apple Silicon, .dmg)" src="https://img.shields.io/badge/%E2%AC%87%20Download-macOS%20(Apple%20Silicon%20.dmg)-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <img alt="Windows: Preview, segera hadir" src="https://img.shields.io/badge/Windows-Preview%20%E2%80%94%20Segera%20Hadir-9aa0a6?style=for-the-badge&logo=windows&logoColor=white">
</p>

<sub>Unduh langsung: [PutaranFile-macOS-arm64.dmg](https://github.com/xvierpalopo/putaranfile/releases/latest/download/PutaranFile-macOS-arm64.dmg) · checksum di `SHA256SUMS.txt` pada halaman rilis · Windows akan aktif di Milestone 6.</sub>

## Fitur

- **Liquid Glass Donut** — muncul di kursor saat ⌥ + seret file. Kaca bening berbasis Metal, satu langkah: lepas di irisan, selesai.
- **Format kontekstual pintar** — irisan menyesuaikan jenis file (foto, video, PDF, dokumen, tabel, audio, arsip). Format yang sering Anda pilih naik ke sisi depan; Tab atau scroll membalik ke sisi lain.
- **Kompres 3 tingkat** (Ringan / Seimbang / Kuat) untuk foto, video, audio, dan PDF. Tidak pernah menimpa file asli dan tidak pernah membuat file yang lebih besar.
- **Remove BG foto & video, offline** — BiRefNet + dekontaminasi warna, tepi bersih tanpa halo putih. Video keluar sebagai HEVC Alpha, ProRes 4444, atau MP4 green screen.
- **Merge PDF, Kompres ZIP, Extract arsip, 720p.**
- **0,0% CPU saat diam** — tidak ada daemon; proses AI hanya hidup selama pekerjaan berjalan, dan batal berarti berhenti seketika.
- Klik kanan di Finder: **Remove BG Pro** (Quick Action).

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

## Catatan lisensi

PutaranFile berlisensi **MIT**. Ia memakai komponen lain yang diunduh ke Mac Anda, bukan dibundel: Filee (MIT), BiRefNet (MIT), PyMatting (MIT), FFmpeg (LGPL/GPL, Anda pasang sendiri), dan **MatAnyone (S-Lab License 1.0 — hanya non-komersial)**. **Remove BG video memakai MatAnyone, jadi fitur itu hanya untuk pemakaian non-komersial**; Remove BG foto tidak. Rincian di [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Bangun dari sumber

Hanya butuh Command Line Tools (tanpa Xcode):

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
windows/                               # (disiapkan untuk Milestone 6, belum ada)
```

Rilis dibuat otomatis oleh GitHub Actions saat tag `v*.*.*` didorong (`.github/workflows/release.yml`).

---

## English summary

**PutaranFile** is a macOS menu-bar app: hold **⌥ and drag a file** to get a glass "Donut" at your cursor with context-aware actions: convert formats, compress (3 levels), merge PDFs, and **offline AI background removal for photos and video** (no white halo; HEVC-alpha / ProRes 4444 / green-screen MP4). Idle CPU is 0.0%.

- **Download:** [latest release](https://github.com/xvierpalopo/putaranfile/releases/latest) → `PutaranFile-macOS-arm64.dmg` (macOS 14+, Apple Silicon). Windows: preview, coming soon.
- **First open:** the build is ad-hoc signed, not notarized. Run `xattr -cr /Applications/PutaranFile.app`, or *System Settings → Privacy & Security → Open Anyway*.
- **First-Run Setup:** press **Siapkan Engine** in the popover. It downloads `filee` (SHA256-verified), the Python engine and the AI models (~2 GB, with progress and Cancel). It also tells you how to install `ffmpeg` and Python 3.12 with Homebrew (`brew install ffmpeg python@3.12`).
- **Licences:** MIT for this code. **Video background removal uses MatAnyone (S-Lab License 1.0), non-commercial only.** See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

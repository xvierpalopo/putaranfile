# HANDOFF — Milestone 7 selesai (v0.3.0): rilis bundel tanpa prasyarat, empat unduhan

Tanggal: 2026-12-04 · App: **PutaranFile** (`app.putaranfile`) · Repo: https://github.com/xvierpalopo/putaranfile (branch `main`).
Baca juga `docs/PLAN.md` (§11 kontrak M7) dan `docs/GLOSSARY.md`. Riwayat M1–M6 ada di git dan PLAN.

## 1. Ringkasan rilis
Python 3.12, ffmpeg, `filee`, dan model foto sekarang ikut di dalam paket (dicek SHA256 waktu dirakit): tidak ada lagi Homebrew, winget, atau Python yang harus dipasang. Dua varian per OS: **Standard** (konversi, kompres, Remove BG foto; modul Video 1 klik di dalam app) dan **Full** (PyTorch + MatAnyone ikut, video langsung jalan). Semua berkas di bawah batas 2 GiB per file GitHub Releases, jadi tidak ada yang dilewati atau dipecah.

## 2. Ukuran (aset rilis v0.3.0, run tag 47225451972, commit `a7c9606`; byte persis dari halaman rilis)
| Berkas | Byte | GiB |
|---|---|---|
| `PutaranFile-macOS-arm64.dmg` | 1.180.184.109 | 1,10 |
| `PutaranFile-macOS-arm64-Full.dmg` | 1.385.265.300 | 1,29 |
| `PutaranFile-Windows-x64.zip` | 1.292.971.020 | 1,20 |
| `PutaranFile-Windows-x64-Full.zip` | 1.522.940.017 | 1,42 |
Batas: 2.147.483.647 B. Terbesar (Windows Full) = 71% dari batas. `SHA256SUMS.txt` dibuat oleh job `release`. Diverifikasi pada unduhan ulang dari halaman rilis: `shasum -a 256 -c` OK untuk keempat berkas, `hdiutil verify` VALID untuk kedua `.dmg`. Rilis: https://github.com/xvierpalopo/putaranfile/releases/tag/v0.3.0

## 3. Perbaikan terakhir sebelum tag
`package-windows` (run 47215725970) merah di kedua varian: assert "tidak ada `__pycache__` di dalam paket" (`BundledE2E.cs`) menemukan 5 folder. Penyebab: `doctor` di tes mengimpor `pymatting`, dan numba menulis cache JIT di sebelah sumbernya; `NUMBA_CACHE_DIR` hanya diatur di `Sidecar.Runner` dan `Setup`, tidak di `Runtime.Environment_`. Perbaikan (commit `ec9aab6`): `NUMBA_CACHE_DIR` pindah ke `Runtime.Environment_` (dua duplikat dihapus), pesan assert menyebut folder yang melanggar. Run berikutnya: `package untouched: no __pycache__ inside bundled` lolos di Standard dan Full. macOS tidak disentuh.

## 4. Verifikasi (run 47221276293, `workflow_dispatch` pada `ec9aab6`)
| Job | Hasil |
|---|---|
| `build-macos` | 104 tes / 22 suite lulus |
| `build-windows` | 124 lulus, 2 dilewati, 0 gagal; selftest offscreen `PASS all checks` |
| `windows-e2e` (installer gaya v0.2.0, jaringan) | hijau |
| `package-macos` standard / full | hijau |
| `package-windows` standard / full | hijau: smoke exe terpublikasi, E2E nol-prasyarat pada zip terurai (PATH = System32 saja): foto nyata, konversi filee, kompres ffmpeg; Full juga video nyata (WebM vp9, `alpha_mode=1`) dan cancel (0 proses python/ffmpeg, 0 file parsial) |
| `release` | hijau (pada dispatch tidak menerbitkan rilis; hanya mengunggah `release-files`). Run tag 47225451972: semua hijau; `build-macos` sempat dibatalkan GitHub karena tidak dapat runner `macos-15` (antre 15 menit, tanpa langkah), lalu hijau pada `gh run rerun --failed` |

Artefak `windows-selftest-screens` (dilihat langsung, 24 PNG): Popover rapi dan terbaca. Donut gelap: irisan, ikon, label jelas. **Donut terang: berbadan abu-abu semi-transparan, label terbaca, tetapi teks latar tembus dan memotong label (Remove BG, Kompres, WEBP, PNG), jadi belum "tajam".** Latar selftest berupa teks padat (kasus terburuk) dan render offscreen tidak punya blur backdrop, jadi di desktop nyata bisa lebih baik; belum dibuktikan.

## 5. Belum diverifikasi / risiko
- **Windows Preview belum dijalankan manusia di PC sungguhan**: drag global Ctrl+seret dari Explorer, DPI/multi-monitor, Donut nyata di atas desktop, SmartScreen, GPU (CUDA/DirectML/NVENC/AMF/QSV). Runner CI tanpa GPU.
- Gatekeeper di Mac lain (rilis ad-hoc, tidak ternotarisasi) dan klik nyata "Remove BG Pro" di Finder tetap belum terbukti.
- Kontras Donut terang Windows: pekerjaan `akhirdepan`, belum dikerjakan.
- MatAnyone = S-Lab, non-komersial (fitur video). Mac Intel dan macOS < 14 tidak didukung. Rilis tanpa tanda tangan (macOS ad-hoc, Windows tanpa Authenticode).
- `requirements.*.lock.txt` memin versi PyPI/pytorch.org; bisa hilang. Ukur ulang bila lock berubah.

## 6. Checklist uji manual singkat (±10 menit per OS)
**Mac lain (Apple Silicon, macOS 14+, tanpa Homebrew/Python):**
1. Unduh `.dmg` dari halaman rilis; `shasum -a 256 -c SHA256SUMS.txt` (pada berkas yang diunduh) dan `hdiutil verify` VALID.
2. Seret ke Applications, klik kanan → Buka (Gatekeeper). Quick Setup: semua baris **Siap Pakai (Bundled)**, 0 unduhan.
3. Tahan ⌥ Option, seret foto: Donut muncul di kursor. Remove BG satu foto → PNG tanpa halo putih. Konversi PNG→JPG dan Kompres.
4. Varian Full: Remove BG video 2–3 dtk, lalu cancel di tengah: Activity Monitor tanpa `python`/`ffmpeg` sisa.
**PC Windows 10/11 x64 (tanpa Python/ffmpeg):**
1. Unduh zip, `Get-FileHash <zip> -Algorithm SHA256` cocok dengan `SHA256SUMS.txt`. Ekstrak, jalankan `PutaranFile.exe` (SmartScreen: More info → Run anyway).
2. Quick Setup: semua **Siap Pakai (Bundled)**. Tahan **Ctrl**, seret foto dari Explorer: Donut di kursor, bening, Tab/roda mouse membalik sisi, Esc menutup; coba monitor kedua dan DPI 125/150%. Perhatikan kontras mode terang.
3. Remove BG foto, Konversi, Kompres; file baru di samping asli. Full: video 2–3 dtk → `.webm` ber-alpha, cancel → Task Manager bersih.
4. Pasang ke Menu → klik kanan foto → **Remove BG Pro (PutaranFile)**; Hapus dari Menu → kunci registri hilang. Idle 1 menit: 0% CPU.
5. Ada GPU? Catat vendor di kartu perangkat dan apakah encoder (NVENC/AMF/QSV) dipakai; coba juga CPU saja.
Catat hasil sebagai issue GitHub (sertakan `smart-rembg --detect-hardware` dan versi Windows).

## 7. Langkah berikut yang disarankan
Tunggu hasil uji manual §6, lalu: (1) perbaiki kontras Donut terang Windows; (2) ukur profil `full` NVIDIA CUDA bila ada GPU; (3) tanda tangan Authenticode/notarisasi hanya bila ada sertifikat.

## 8. Menjalankan ulang
```
swift build -c release && swift test                                   # macOS
dotnet test windows/PutaranFile.Windows.sln -c Release                 # Windows
dotnet run --project windows/PutaranFile.App -c Release -- --selftest out-dir
git tag vX.Y.Z && git push origin vX.Y.Z                               # memicu .github/workflows/release.yml
```
`workflow_dispatch` membangun dan mengemas semuanya tanpa membuat rilis; job `release` hanya menerbitkan pada tag `v*`.

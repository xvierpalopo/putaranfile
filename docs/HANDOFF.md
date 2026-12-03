# HANDOFF — Milestone 6 selesai (v0.2.0), menunggu uji manual di PC Windows sungguhan

Tanggal: 2026-12-04 · App: **PutaranFile** (`app.putaranfile`) · Repo: https://github.com/xvierpalopo/putaranfile (branch `main`).
Rilis: **v0.2.0** https://github.com/xvierpalopo/putaranfile/releases/tag/v0.2.0 (workflow run 47195410505: `build-macos`, `build-windows`, `windows-e2e`, `release` semuanya hijau).
Baca juga `docs/PLAN.md` (§9 kontrak M5, §10 kontrak M6) dan `docs/GLOSSARY.md`. Catatan M1–M5 yang tidak berubah ada di riwayat git dan PLAN.

## 1. Yang terbit di v0.2.0
| Berkas | Ukuran | Catatan |
|---|---|---|
| `PutaranFile-macOS-arm64.dmg` | **685.424 B (669 KiB)** | `hdiutil verify` VALID; macOS 14+, Apple Silicon, ad-hoc (tidak ternotarisasi) |
| `PutaranFile-Windows-x64-Portable.zip` | **60.591.865 B (57,8 MiB)** | `PutaranFile.exe` single-file self-contained (.NET 8 + WPF, tanpa trimming) 65,96 MB terurai, skrip smart-rembg, `install-context-menu.ps1`, `README-WINDOWS.txt`, LICENSE, notices. Tanpa model AI, tanpa Python |
| `SHA256SUMS.txt` | 197 B | checksum kedua berkas; `shasum -c` OK pada unduhan ulang dari halaman rilis |

Isi rilis: Quick Setup (layar sekali jalan), profil modular `core`/`photo`/`full`, deteksi GPU Apple/NVIDIA/AMD/Intel/CPU, port Windows Preview (WPF), Kelola Penyimpanan, README baru, About + Topics GitHub terpasang.

## 2. Ukuran disk nyata per profil (terpasang dari nol, `--no-cache-dir`, `.downloads` kosong)
| Profil | macOS (MiB/GiB) | Windows tanpa GPU (windows-e2e, run 47195410505) |
|---|---|---|
| `core` | 297 MiB | 370 MB = 353 MiB (filee Windows lebih besar) |
| `photo` | ±1,71 GiB (1.840 MB, nilai `Profile.estimateBytes`) | 1.888 MB = 1,76 GiB (filee 370 + model 973 + mesin Python 543) |
| `full` | 2,34 GiB (2.391 MiB) | 3.424 MB = 3,19 GiB (+ video-module 1.521 MB: PyTorch CPU + MatAnyone) |

NVIDIA `full` (wheel PyTorch CUDA) ≈ 7 GB **perkiraan**, CI tidak punya GPU. UI Windows (`PopoverView.EstimateFor`) sudah memakai angka terukur ini.
Catatan: permintaan sesi ini menyebut macOS `photo` 1,75 GiB, tetapi nilai terukur di kode (1.840 MB) = 1,71 GiB; yang dipakai README/docs adalah nilai kode. Log ukur macOS asli ada di scratchpad sesi M6 bagian 1 dan sudah dihapus; ukur ulang bila ingin memastikan (`PUTARANFILE_HOME=/tmp/x PutaranFile --setup`).

## 3. Verifikasi (run tag v0.2.0)
| Cek | Hasil |
|---|---|
| macOS `swift test` (CI `macos-15`) | **90 tes / 16 suite lulus** (model, filee, ffmpeg dilewati sendiri) |
| Windows `dotnet test` (CI `windows-latest`) | **111 lulus, 1 dilewati** (E2E, hanya jalan di job `windows-e2e`), 0 gagal |
| Selftest WPF (offscreen) | 24 PNG (Donut terang/gelap × foto/video/PDF/campuran × Side A/B, Popover utama/Quick Setup/Chips/Pengaturan) dirender dari `dotnet run` **dan** dari `exe` hasil publish di zip; `all checks` PASS |
| Uji asap exe terpublikasi | `--install-menu` menulis kunci HKCU yang benar, `--uninstall-menu` menghapusnya |
| `windows-e2e` (runner AMD64 tanpa GPU) | filee zip (SHA256) → `photo` → `doctor` ok → foto nyata → PNG RGBA → `full` → `doctor` ok → video 1 dtk → WebM `vp9`, `alpha_mode=1` → cancel: **0 proses python/ffmpeg tersisa, 0 file parsial** |
| Artefak `windows-selftest-screens` (dilihat langsung) | Popover: rapi, tidak terpotong, teks terbaca, kartu Setup dan Pengaturan lengkap. Donut gelap: irisan, ikon, label jelas. **Donut terang: tampil bening dan tidak hitam/terpotong, tetapi pucat (irisan dan label abu-abu tipis di atas latar krem), kontrasnya paling lemah di antara semua tangkapan.** Render offscreen tidak punya blur backdrop, jadi tampilan nyata bisa berbeda |
| Ruang lingkup yang tidak disentuh | fitur macOS (`Sources/`, `Tests/`), algoritma `tools/smart-rembg/` |

## 4. Belum diverifikasi / risiko (jujur)
- **Windows Preview belum pernah dijalankan di PC sungguhan oleh manusia.** CI membuktikan logika, render offscreen, registri, dan pekerjaan AI nyata di CPU; **tidak** membuktikan: drag global Ctrl+seret dari Explorer, perilaku DPI/multi-monitor, tampilan Donut nyata di atas desktop, SmartScreen, GPU (CUDA/DirectML/NVENC/AMF/QSV) — runner CI tidak punya GPU.
- Donut mode terang di Windows pucat (lihat §3); perbaikan kontras = pekerjaan `akhirdepan`, belum dikerjakan.
- NVIDIA/AMD/Intel: jalur DirectML dan CUDA hanya diuji sampai pemilihan paket (`Hardware` tests), bukan eksekusi di GPU.
- Gatekeeper pada Mac lain dan klik mouse nyata "Remove BG Pro" di Finder: tetap belum terbukti (dari M5/M4).
- Rilis tanpa tanda tangan (macOS ad-hoc, Windows tanpa Authenticode): peringatan Gatekeeper/SmartScreen wajar, sudah dijelaskan di README.
- `requirements.*.lock.txt` memin versi PyPI/pytorch.org; bisa hilang suatu hari. Ukur ulang ukuran profil bila lock berubah.
- MatAnyone = S-Lab, **non-komersial** (fitur video). Mac Intel dan macOS < 14 tidak didukung.
- Peringatan CI (Node 20 deprecated, CA1416 pada tes `JobObject`, xUnit2029) hanya informasi.
- Disk lokal: sesi ini menghapus scratchpad 2,9 GB milik sesi bagian 1 (SDK .NET, rumah uji Setup). Sisa `~/.nuget` ±98 MB dan scratchpad sesi lama lain (±506 MB, `/private/tmp/claude-501/s/904088346850`) tidak disentuh.

## 5. Checklist uji manual di PC Windows sungguhan (±15 menit)
1. Unduh zip dari halaman rilis, cocokkan `Get-FileHash .\PutaranFile-Windows-x64-Portable.zip -Algorithm SHA256` dengan `SHA256SUMS.txt`.
2. Ekstrak, jalankan `PutaranFile.exe`. SmartScreen: More info → Run anyway. Ikon ⊚ muncul di area notifikasi.
3. Quick Setup muncul sekali: GPU/CPU terdeteksi benar? Pilih `core`, tekan **Simpan & Siapkan Engine**: progres jalan, filee terunduh, **Batal** di tengah lalu **Siapkan Engine** lagi (harus melanjutkan unduhan, bukan mulai dari nol).
4. Tahan **Ctrl**, seret foto dari Explorer: Donut muncul **di kursor**, bening (tidak hitam solid, tidak terpotong), Tab/roda mouse membalik sisi, Esc menutup. Coba di monitor kedua dan DPI 125/150%.
5. Konversi satu file (mis. PNG → JPG) dan Kompres (3 level): file baru di samping asli, asli utuh.
6. Pengaturan → **Buka Pengaturan Awal…** → pilih `photo` (pasang Python 3.12 dan ffmpeg lewat perintah `winget` di kartu): Remove BG satu foto → PNG tanpa halo putih di atas latar gelap.
7. Pengaturan → **Buka Pengaturan Awal…** → `full`: Remove BG video 2–3 dtk → `.webm` ber-alpha (putar di Chrome/OBS). Cancel di tengah: Task Manager tanpa `python.exe`/`ffmpeg.exe` sisa.
8. Ada GPU? Catat vendor yang tampil di kartu perangkat dan apakah encoder (NVENC/AMF/QSV) dipakai; coba juga **CPU saja**.
9. Pengaturan → Pasang ke Menu: klik kanan foto → **Remove BG Pro (PutaranFile)** (Windows 11: Show more options). Lalu **Hapus dari Menu**; kunci registri hilang.
10. Pengaturan → Penyimpanan: ukuran mendekati §2; **Hapus Modul Video**, lalu **Hapus Semua AI**: folder `%LOCALAPPDATA%\PutaranFile` mengecil dan app tetap hidup.
11. Idle: Task Manager, `PutaranFile.exe` 0% CPU selama 1 menit, tanpa proses anak.
Catat hasilnya sebagai issue di GitHub (sertakan `smart-rembg --detect-hardware` dan versi Windows).

## 6. Langkah berikut yang disarankan
Satu per satu, tunggu hasil uji manual §5: (1) perbaiki kontras Donut terang di Windows; (2) bila ada GPU NVIDIA di tangan, ukur profil `full` CUDA dan perbarui angka 7 GB; (3) pertimbangkan tanda tangan Authenticode/notarisasi hanya bila ada sertifikat.

## 7. Menjalankan ulang
```
swift build -c release && swift test                                   # macOS, 90 tes
scripts/make-dmg.sh && hdiutil verify dist/PutaranFile-macOS-arm64.dmg
dotnet test windows/PutaranFile.Windows.sln -c Release                 # Windows, 111 lulus + 1 dilewati
PUTARANFILE_E2E=1 dotnet test windows/PutaranFile.Windows.sln -c Release --filter FullyQualifiedName~WindowsE2E   # unduhan nyata, butuh jaringan dan ±3,5 GB
dotnet run --project windows/PutaranFile.App -c Release -- --selftest out-dir   # merender layar ke PNG
git tag vX.Y.Z && git push origin vX.Y.Z                               # memicu .github/workflows/release.yml
```
`workflow_dispatch` membangun semuanya tanpa membuat rilis. Job `release` hanya bergantung pada `build-macos` dan `build-windows`; `windows-e2e` (±8 menit, jaringan) berjalan paralel dan tidak menahan rilis, jadi cek hasilnya sendiri sebelum menandai rilis stabil.

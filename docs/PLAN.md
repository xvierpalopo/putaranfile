# PLAN — PutaranFile (macOS 14+, Apple Silicon)

Status: **M1–M7 selesai; M8 (v0.4.0, Control Center, login senyap, pintasan bebas bentrok) lihat §12**; M7 (v0.3.0, rilis bundel tanpa prasyarat) lihat §11; M6 (Windows + profil modular + Quick Setup) lihat §10 (M5: app portabel, First-Run Setup, `.dmg`, rilis GitHub; lihat §9 dan `docs/HANDOFF.md`). Sebelumnya: **M1, M2, M3, dan M4 selesai** (M4: Donut kontekstual, Kompres, Merge/ZIP/Extract, Quick Action diperkeras; lihat `docs/HANDOFF.md`) (bukti di `docs/HANDOFF.md`; Task 0 hotfix RGB/alpha video dan Tahap A/B/C juga selesai). Menunggu review akhir. Kontrak §3.1 kini terverifikasi terhadap `filee` 2.5.0 asli; §3.2 mencakup `--edge-mode` dan `mp4-greenscreen`.

## 0. Hasil cek environment (2026-12-03, mesin ini)

| Item | Hasil | Dampak |
|---|---|---|
| macOS / arch | 14.8.9 / arm64 | Cocok target. `.glassEffect()` tidak ada → replikasi manual (sesuai brief). |
| Swift | 6.0.3 (Command Line Tools saja) | `swift build` jalan. |
| `xcodebuild` | **TIDAK ADA** (tidak ada Xcode.app) | Kriteria "xcodebuild Release" tidak bisa; pakai `swift build -c release` (diizinkan brief). |
| Compiler Metal (`metal`/`metallib`) | **TIDAK ADA** (dicari di PATH, CLT, Homebrew) | `.metal` tidak bisa dikompilasi offline; `.layerEffect`/`.colorEffect` butuh `.metallib` prakompilasi → **tidak bisa**. Lihat D1. |
| `filee` | **tidak ada** di PATH, Filee.app tidak terpasang | Perlu install (D4). |
| `python3` | default 3.14.6; juga ada 3.12.13 (Homebrew) | Pakai **3.12** untuk venv (torch/onnxruntime belum tentu punya wheel 3.14+). |
| `ffmpeg`/`ffprobe` | ada (`/opt/homebrew/bin`) | Cukup; cek encoder `prores_ks` & `hevc_videotoolbox` alpha di M1. |
| **Disk bebas** | **3.9 GiB dari 460 GiB (100% penuh)** | **Risiko terbesar.** Lihat D2. |

## 1. Keputusan yang butuh persetujuan

- **D1 — Shader Metal tanpa Xcode.** Rekomendasi: `MTKView` transparan di atas `NSVisualEffectView`, shader MSL **dikompilasi saat runtime** (`MTLDevice.makeLibrary(source:)`, tidak perlu toolchain). Menggambar *specular rim* mengikuti kursor + tepi bias kromatik halus; redraw hanya saat kursor bergerak/animasi (GPU idle = 0). Batasan jujur: shader **tidak bisa membelokkan wallpaper di belakang** (itu juga tak mungkin dengan `.layerEffect` — hanya mengambil sampel layer sendiri); "refraksi" = lensa pada gradien/ikon internal + blur backdrop dari `NSVisualEffectView`. Alternatif: pasang Xcode (~10+ GB, tidak muat di disk saat ini) lalu pakai `.layerEffect` murni.
- **D2 — Disk.** Estimasi kebutuhan sidecar: BiRefNet ONNX 0,97 GB (terukur: 972.666.916 byte) + torch & deps ~0,8–1,2 GB (estimasi) + bobot MatAnyone ~0,15 GB (estimasi) + onnxruntime/opencv/pymatting ~0,15 GB + paket Filee (estimasi 0,2–0,4 GB) ≈ **2,3–3,0 GB, puncak lebih besar saat `pip install`**, vs. 3,9 GB bebas. Rekomendasi: **kosongkan ≥ 6 GB dulu**. Kandidat cache yang bisa dibuat ulang: `~/.cache/uv` 14 GB, `~/Library/Caches/pip` 1,0 GB, `~/Library/Caches/Homebrew` 971 MB. Saya **tidak menghapus apa pun** tanpa perintah Anda. Venv + model ditaruh di dalam `tools/smart-rembg/` (`.venv/`, `models/`) agar mudah dibuang; `pip --no-cache-dir`.
- **D3 — Lisensi MatAnyone = S-Lab License 1.0 (hanya non-komersial).** BiRefNet (MIT), pymatting (MIT), Filee (MIT) aman. MatAnyone dan bobotnya hanya untuk pemakaian non-komersial: OK untuk app pribadi; **tidak boleh dijual/didistribusikan komersial**. Dicatat di `docs/HANDOFF.md` dan `tools/smart-rembg/README`.
- **D4 — Install `filee` (SELESAI di M3: dipasang portable di `tools/filee/`, hanya CLI dipakai, `install.sh` tidak dijalankan; SHA256 cocok).** Catatan asli: Rilis v2.5.0 `osx-arm64.tar.gz` + `install.sh` (macOS berstatus *preview*, ad-hoc signed, **tidak ternotarisasi** → butuh hapus atribut quarantine). Sebelum menjalankan: baca `install.sh`, verifikasi `SHA256SUMS`. Catatan benturan: Filee.app punya Donut Option+drag sendiri — jangan dijalankan bersamaan dengan App kita (pilih: pasang CLI saja bila `install.sh` mengizinkan). Dijalankan di M3 setelah Anda setuju.
- **D5 — Nama app (final, disetujui):** Display Name `PutaranFile`, identifier/CLI `putaranfile`.
- **D6 — Bahan uji e2e.** Idealnya Anda sediakan 1 foto produk bg putih (nyata, tepi rambut/kain lebih bagus) + 1 klip 2–3 dtk. Kalau tidak, saya pakai foto CC0 dari internet + klip yang dibuat dari ffmpeg.

## 2. Arsitektur

```
 Option+drag ─► DonutController ─► Donut (NSPanel, non-activating) ─ pilih Slice ─┐
 Menu bar popover (Drop Zone, Jobs, Recent) ───────────────────────────────────────┤
 Finder Quick Action ─► putaranfile://<action>?f=… ─► URLHandler ───────────────────┤
                                                                                   ▼
                                                       JobCenter (actor): antrean, state, cancel
                                                                                   │
                                                       ProcessRunner (posix_spawn, process group baru)
                                                          ├─ filee convert … --json       (konversi)
                                                          └─ smart-rembg photo|video …    (NDJSON)
                                                                   └─ ffmpeg (anak dari smart-rembg)
```

Layout repo (Swift Package, tanpa dependency pihak ketiga):
```
Package.swift                 # targets: DonutCore (lib), PutaranFile (exe), DonutCoreTests
Sources/DonutCore/            # Contracts.swift, ProcessRunner.swift, JobCenter.swift, SlicePlanner.swift
Sources/PutaranFile/           # App, MenuBar, DonutPanel, GlassView(Metal), QuickActions
Tests/DonutCoreTests/
scripts/bundle.sh             # swift build -c release → PutaranFile.app (Info.plist LSUIElement, ad-hoc codesign)
scripts/install-quick-actions.sh
tools/smart-rembg/            # pyproject, smart_rembg/, tests/, .venv/ (gitignore), models/
docs/{PLAN,GLOSSARY,HANDOFF}.md
```

### Aturan proses (anti-daemon)
- Sidecar hanya lahir di `ProcessRunner.run(job)`. Spawn dengan `posix_spawn` + `POSIX_SPAWN_SETPGROUP` (grup proses sendiri).
- Cancel: `killpg(SIGTERM)` → tunggu 3 dtk → `killpg(SIGKILL)`. `smart-rembg` menangani SIGTERM: hentikan ffmpeg anak, hapus file keluaran parsial, kirim Event `cancelled`, exit 130.
- Pengaman ganda: `smart-rembg` memantau PPID (jika App mati mendadak → keluar sendiri); App mengirim kill ke semua grup aktif di `applicationWillTerminate`.
- Konkurensi: maks 2 Job aktif; Job video eksklusif (RAM/GPU).
- Verifikasi: `pgrep -fl 'smart-rembg|ffmpeg|filee'` kosong saat idle dan setelah cancel.

## 3. Kontrak (terkunci sebelum UI)

### 3.1 `filee` (diadopsi apa adanya dari docs resmi, tidak diubah)
- Konversi: `filee convert <file…> --to <fmt> -o <dir> --json [--quality N] [--overwrite|--skip]`
- Format kontekstual: `filee formats <ext> --json` (daftar target valid untuk ekstensi itu).
- Keluaran `--json` = **satu dokumen** di akhir (bukan stream): `{target, converted, skipped, failed, files:[{source,state:"done|failed|…",outputs:[…],error?}]}`.
- Exit: `0` ok · `1` ada gagal/dibatalkan · `2` argumen/format salah · `3` tidak ada yang dikonversi. **Jangan percaya exit code saja** — baca `state`/`outputs`.
- Konsekuensi UI: tidak ada progress persen dari `filee` → tampil indeterminate + hitungan file; cancel = `killpg`.
- **Terverifikasi di M3:** `filee formats <ext> --json` = `{id,name,category,extensions,writable,targets:[…],withEngines:[…]}` (hanya `targets` yang bawaan); `--json` mencetak satu dokumen di stdout dan progres `{"event":"progress","fraction":0..1}` di stderr; nama bentrok ditambah angka (` (2)`), bawaan tidak menimpa; **filee meninggalkan file parsial bila dibunuh** → app menulis ke staging `.putaranfile-<id>` dan hanya memindahkan hasil yang selesai; `filee-cli` memakai ffmpeg Homebrew sebagai anak proses (satu process group, `killpg` cukup). Engine opsional (pandoc/LibreOffice) **tidak dipasang**: rtf/odt/odp tidak ditawarkan.

### 3.2 `smart-rembg` (NDJSON di stdout, log bebas di stderr)
```
smart-rembg photo <in> -o <out.png>                      [--model birefnet-general]
smart-rembg video <in> -o <out-stem> [--format prores4444|hevc-alpha|both] [--max-size 720]  # → <stem>_prores4444.mov, <stem>_hevc_alpha.mov
smart-rembg doctor --json     # cek venv, model, ffmpeg, encoder → {ok, missing:[…]}
smart-rembg setup             # satu-satunya perintah yang boleh mengunduh model (eksplisit)
```
Event (satu JSON per baris):
```
{"event":"start","job":"photo|video","input":"…"}
{"event":"progress","stage":"mask|matting|encode|download","pct":0-100}   // pct = progres TOTAL job, naik monoton
{"event":"done","outputs":["…png|…mov"],"elapsed_s":12.3}
{"event":"error","code":"E_INPUT|E_MODEL_MISSING|E_FFMPEG|E_RUNTIME","message":"…"}
{"event":"cancelled"}
{"event":"doctor","ok":true,"missing":[],"info":{"mps":true}}   // hanya untuk `doctor`
```
stdout = event NDJSON saja (cetakan library, juga yang native, dialihkan ke stderr). Keluaran dibuat sebagai `<file>.partial` lalu di-rename atomik; sisa `.partial` dari proses yang di-SIGKILL dibersihkan di awal job berikutnya.
Exit: `0` ok · `1` runtime · `2` argumen/input · `3` model/dependensi belum ada (jalankan `setup`) · `130` dibatalkan.
Job tidak pernah mengunduh apa pun (offline murni).

### 3.3 Tipe Swift (`Contracts.swift`)
`JobEvent` (Codable, cocok 1:1 dengan Event di atas + `fileeResult`), `JobState = queued|running|done|failed|cancelled`, `Action = .convert(String) | .removeBG(Media)`, `Media = photo|video`. Satu sumber kebenaran; UI hanya bergantung pada ini.

## 4. Engine AI

**Foto:** BiRefNet-general ONNX (`onnxruntime`, **CPU EP default**: CoreML EP diuji dan >400 dtk vs 17 dtk di CPU, jadi hanya opt-in via `SMART_REMBG_EP=coreml`) → alpha → `pymatting.estimate_foreground_ml` (dekontaminasi warna) → PNG RGBA. Batas: sisi panjang ≤ 4096 (pymatting mahal di resolusi besar; shortcut dicatat).
**Video:** frame awal → BiRefNet → mask → MatAnyone (`torch==2.7.1` `mps`, `PYTORCH_ENABLE_MPS_FALLBACK=1`; torch 2.15 crash di macOS 14 karena memakai API MPS macOS 15 → jangan di-upgrade tanpa uji ulang) → frame RGBA dialirkan lewat pipe ke ffmpeg (tidak menulis PNG per frame — disk sempit) + audio asli → `prores_ks -profile:v 4444 -pix_fmt yuva444p10le` dan/atau `hevc_videotoolbox -alpha_quality … -tag:v hvc1`. Frame disimpan di RAM → klip uji 2–3 dtk; klip panjang = di luar scope M1 (`--max-size` membatasi).
Uji tanpa halo: composite di atas hitam; metrik = rata-rata luminans pita tepi (alpha 0,05–0,95) harus lebih rendah daripada cutout naif (alpha dari BiRefNet × RGB asli) — otomatis di pytest, plus pengecekan visual.

## 5. Desain Liquid Glass (macOS 14)

Lapisan Donut (bawah → atas), semua di satu `NSPanel` (`.borderless`, `.nonactivatingPanel`, level `.popUpMenu`, `canJoinAllSpaces`, `ignoresMouseEvents=false`, terdaftar sebagai drop target `.fileURL`):
1. `NSVisualEffectView` (`.underWindowBackground`, `behindWindow`, alpha 0,65, appearance mengikuti sistem; direvisi di M3 karena `.hudWindow` + `vibrantDark` menumpuk jadi abu-abu pekat) di-mask persis bentuk irisan (SDF yang sama dengan shader) → blur backdrop nyata, lubang tengah bening.
2. `MTKView` transparan: shader MSL runtime — SDF irisan → normal tepi → rim spekular tipis dan tajam yang menghadap kursor, bevel dalam, tepi kromatik tipis, garis rambut gelap untuk latar putih; badan nyaris bening (alpha 0,035–0,07). Redraw on-demand.
3. SwiftUI (`NSHostingView`): Slice, ikon SF Symbols, label, caption di bawah ring. Kontras: tanpa scrim; halo gelap bertingkat langsung di teks/ikon.
Animasi: `spring(response: 0.35, dampingFraction: 0.72)` untuk muncul; flip Side = `rotation3DEffect` sumbu Y + spring; seleksi Slice = scale + glow. Hitung FPS dengan `NSView.displayLink` di build debug (Instruments tidak ada tanpa Xcode).
Trigger: `NSEvent.addGlobalMonitorForEvents` (`flagsChanged`, `leftMouseDragged`, `keyDown` Tab, `scrollWheel`); baca `NSPasteboard(name: .drag)` untuk memastikan yang di-drag adalah file. Izin Accessibility via `AXIsProcessTrustedWithOptions` + layar onboarding singkat yang menjelaskan alasannya dan membuka System Settings.
Menu bar: `MenuBarExtra(.window)` berlapis `NSVisualEffectView` `.popover`: Drop Zone, daftar Job (progress + tombol cancel), Recent (20 terakhir).
Finder: workflow Quick Action (dibuat skrip, tanpa Automator.app) → `open "putaranfile://removebg?f=<urlencoded>"`; URL scheme dipilih karena `open -a --args` tidak sampai ke app yang sudah berjalan.

## 6. Milestone (vertical slice, tiap akhir = Full Checkpoint + `docs/HANDOFF.md`)

| M | Isi | Bukti selesai |
|---|---|---|
| **M1** | `tools/smart-rembg/`: venv py3.12, `setup`, `doctor`, `photo`, `video`, cancel bersih, pytest kontrak. | (a) PNG RGBA uji halo lulus (metrik + gambar di atas hitam); (b) `.mov` ProRes 4444 + HEVC alpha: `ffprobe` menunjukkan `yuva444p10le` / alpha; (c) cancel di tengah → `pgrep` kosong + tanpa file parsial. |
| **M2** | Shell Swift: Package, MenuBarExtra, Drop Zone, Donut (glass + Metal), `ProcessRunner` + `JobCenter`, izin Accessibility, `bundle.sh`. | `swift build -c release` lulus; `swift test` (ProcessRunner: spawn `sleep` → cancel → proses hilang; parser NDJSON); screenshot Donut di wallpaper terang & gelap; FPS log. |
| **M3 (selesai)** | Wiring `filee` (Slice format kontekstual 2 Side) + `smart-rembg`, `bundle.sh`, Quick Action Finder, Recent, Pengaturan, feedback progres. | E2E: (a) foto, (b) video 2–3 dtk, (c) 1 konversi via `filee`; `pgrep` bersih saat idle & setelah cancel; skrip install Quick Action terverifikasi dengan `automator`. |
| **M4 (selesai)** | Donut kontekstual per jenis file (tabel Side A/B, auto-exclude, Adaptive Ranking), **Kompres** (3 tingkat) untuk foto/video/PDF/audio, Merge PDF, Kompres ZIP, Extract, 720p, chip aksi di Drop Zone Popover, Quick Action diperkeras. | Kompres nyata (foto 3 tingkat berurutan, video Kuat<Ringan + audio utuh + cancel 0 proses, PDF valid); konversi PDF→PNG/DOCX, DOCX→PDF, MD→PDF/DOCX; sweep 69 target katalog; bundle + idle 0 proses. |
| **M5 (selesai)** | App portabel untuk Mac lain: tanpa path absolut, runtime di `~/Library/Application Support/PutaranFile/`, First-Run Setup (Popover + `--setup`/`--doctor`), `.dmg` ringan, repo publik + GitHub Actions rilis. | `swift build -c release` + `swift test` lulus; `.app` disalin ke folder lain tanpa jejak path pribadi; `--setup` nyata (filee SHA256, venv, model) lalu `--doctor` OK; `hdiutil verify`; audit `git ls-files`; push + tag `v0.1.0`. |
| **M6 (selesai)** | Quick Setup + profil modular `core`/`photo`/`full`, deteksi GPU (Apple/NVIDIA/AMD/Intel/CPU), port Windows (.NET 8 + WPF, tanpa Electron), Kelola Penyimpanan, README baru. | `swift test` 90 lulus (CI); `dotnet test` 111 lulus + 1 dilewati; selftest WPF merender 24 PNG; `windows-e2e` nyata (filee SHA256 → photo → full → foto RGBA → video WebM alpha → cancel 0 proses); `.zip` dan `.dmg` terbit dengan `SHA256SUMS.txt`; tag `v0.2.0`. Belum dicoba di PC Windows sungguhan: checklist di `docs/HANDOFF.md` §5. |

## 7. Risiko & batas verifikasi

- **Drag-drop ke panel yang baru muncul di tengah drag** adalah titik rawan AppKit; bisa dites hanya manual (CLI tidak bisa mensimulasikan drag). Saya sediakan checklist manual dan screenshot, bukan klaim "lulus" otomatis.
- Screenshot Donut butuh izin Screen Recording untuk terminal; kalau tidak ada, saya render panel ke bitmap dari dalam app (`bitmapImageRep`) sebagai gantinya.
- Kecepatan MatAnyone di `mps` (+fallback CPU untuk op yang belum ada) belum diukur; angka waktu dilaporkan setelah M1, bukan dijanjikan.
- `swift test`/XCTest hanya dengan CLT: dicek di awal M2; jika tak tersedia, tes jadi skrip `swift run` asersi.
- macOS 14 Sonoma: `MenuBarExtra`, `NSView.displayLink`, `rotation3DEffect` tersedia; tidak memakai API macOS 15+.
- Distribusi: ad-hoc codesign, tidak ternotarisasi; MatAnyone non-komersial (D3).

### M4: mesin per Action (kontrak)
`Job.engine`: Remove BG → `smart-rembg`; konversi, Merge, Kompres JPG/WebP/HEIC/PDF → `filee`; Kompres PNG/video/audio dan `720p` → `ffmpeg` (Homebrew, sudah dipakai `filee`); ZIP → `/usr/bin/zip`. Alasan (terukur, `filee` 2.5.0): preset `compress-pdf`/`compress-video`/`compress-audio` hanya satu mode dan mengabaikan `--quality`; `compress-image` hanya memengaruhi JPG/WebP/HEIC, PNG lossless saja. Semua selain Remove BG bekerja di staging `.putaranfile-<id>` lalu dipindah dengan nama baru (tidak pernah menimpa); ffmpeg melaporkan progres lewat `-progress pipe:2` (`FFmpegProgress`), zip dan filee tanpa/ dengan persen halus.

## 8. Di luar scope (sengaja dilewati)
Penulisan ulang converter, edit/clone source C# Filee, parser dokumen/CAD/3D, daemon permanen, preferensi di luar tiga pengaturan (ketajaman, format video, lokasi output), auto-update, notarisasi, mode batch video panjang, dependency Swift pihak ketiga, engine opsional filee (pandoc/LibreOffice), font/CAD/3D di Donut.

## 9. M5: portabilitas, Setup, distribusi (kontrak)

**Letak runtime** (`Runtime.home`, `~/Library/Application Support/PutaranFile/`, bentuknya sama dengan `tools/` di repo):
```
filee/Filee.app/…            # tarball resmi Filee 2.5.0 (SHA256 dipin di kode), tanpa install.sh
smart-rembg/                 # smart-rembg, smart_rembg/, requirements.lock.txt (disalin dari Contents/Resources/smart-rembg)
  .venv/  models/  vendor/MatAnyone/   # dipasang Setup (venv py3.12, BiRefNet+MatAnyone, MatAnyone commit terpin)
bin/                         # opsional: tautan ffmpeg / python3.12 milik pengguna
recent.json
```
Urutan pencarian (`Sidecar.locate`): `PUTARANFILE_TOOLS` → `Runtime.home` → (hanya bila bukan `.app` dan tanpa `PUTARANFILE_HOME`) `tools/` di atas biner/cwd untuk `swift run` dan `swift test`. ffmpeg: `PUTARANFILE_FFMPEG` → `home/bin` → `/opt/homebrew/bin` → `/usr/local/bin`; Python 3.12 serupa (`PUTARANFILE_PYTHON`, plus `python@3.12` Homebrew dan python.org). Semua Sidecar dijalankan dengan `PATH` yang sudah ditambah (`Runtime.environment`), karena app yang dibuka dari Finder hanya punya `/usr/bin:/bin:/usr/sbin:/sbin`.

**Setup** (`Setup.status` + `SetupRunner`, `EngineSetup` untuk UI, `PutaranFile --doctor` / `--setup` untuk CLI): lima baris status (filee, ffmpeg, Python 3.12, Mesin AI, Model AI). "Siapkan Engine" mengunduh hanya yang boleh diunduh app: filee (curl, resumable, SHA256 harus cocok sebelum diekstrak), skrip + MatAnyone (tarball commit terpin) + venv + `pip install -r requirements.lock.txt`, lalu `smart-rembg setup` (model) dan `smart-rembg doctor`. ffmpeg dan Python milik pengguna: tampil perintah `brew install …` yang bisa disalin. Semua proses lewat `ProcessRunner` (process group): Batal menghentikan semuanya; yang tersisa hanya `.part` yang bisa dilanjutkan, tidak pernah file setengah jadi yang tampak lengkap (status memeriksa ukuran model persis dan folder kunci hasil `pip`).

**Distribusi:** `scripts/bundle.sh` (hanya skrip Python, LICENSE, THIRD-PARTY-NOTICES di `Resources`; tanpa `PutaranFileTools`), `scripts/make-dmg.sh` (`hdiutil`, `.app` + `/Applications` + `Install Quick Action.command`), `.github/workflows/release.yml` (tag `v*.*.*` / manual, `macos-15`: `macos-14` tidak lagi didukung GitHub). Info.plist tetap tanpa `NSServices` (M4).


## 10. M6: Quick Setup, profil modular, multi-GPU, port Windows (kontrak)

**Keputusan (final dari pemilik):** UI Windows = C# .NET 8 + WPF (tanpa Electron/WebView2); video Windows = `webm-alpha`, `prores4444`, `mp4-greenscreen` (encoder H.264 otomatis nvenc → amf → qsv → x264); GPU: Apple (mps; ONNX CPU untuk foto), NVIDIA (CUDA), AMD/Intel (`onnxruntime-directml` + PyTorch **CPU**), CPU saja; rilis tanpa tanda tangan, `SHA256SUMS.txt`.

**smart-rembg:** `--detect-hardware` (JSON, stdlib saja, jalan sebelum venv ada), `--device auto|gpu|cpu`, `setup|doctor --profile core|photo|full`, `--format webm-alpha`, sinyal batal per OS (`SIGBREAK` di Windows). Lock file dipecah: `requirements.photo.lock.txt` (tanpa onnxruntime dan torch) + `requirements.video.lock.txt` (tanpa torch). Aplikasi memasang **tepat satu** paket onnxruntime (`onnxruntime` / `-directml` / `-gpu`) dan PyTorch hanya untuk `full` (wheel CPU kecuali ada NVIDIA). pip selalu `--no-cache-dir`; `.downloads`/`.part` dihapus setelah ekstrak.

**Quick Setup:** `hasCompletedOnboarding` (UserDefaults / `settings.json`); kartu perangkat + override, tiga profil dengan estimasi ukuran, tingkat kompresi, format video, ketajaman, lokasi output; dua tombol. Pengaturan memuat Kelola Penyimpanan. Penghapusan hanya di dalam Runtime Home dan tidak pernah lewat symlink (checkout pengembang).

**Windows (`windows/`):** `PutaranFile.Core` (net8.0, tanpa UI: katalog, Compress, Jobs/JobCenter, ProcessRunner + `JobObject`, Setup, Storage, Hardware, ExplorerMenu), `PutaranFile.Core.Tests` (xunit), `PutaranFile.App` (WPF dibangun dari kode, tanpa XAML). Runtime di `%LOCALAPPDATA%\PutaranFile`. Menu klik kanan = kunci HKCU `SystemFileAssociations\{image,video}\shell\PutaranFileRemoveBG`.

**CI:** `build-macos` (macos-15), `build-windows` (windows-latest: tes, selftest yang merender layar ke PNG, publish single-file bertekanan tanpa trimming, zip, uji asap exe terpublikasi + registri), `windows-e2e` (unduhan nyata filee/pip/model, foto, video webm-alpha, batal), `release` (checksum gabungan + GitHub Release bila tag).

**Hasil (v0.2.0, run 47195410505):** `.dmg` 685.424 B, `.zip` 60.591.865 B. Ukuran disk terpasang (terukur): macOS `core` 297 MiB / `photo` ±1,71 GiB / `full` 2,34 GiB; Windows tanpa GPU 370 / 1.888 / 3.424 MB (CPU PyTorch; NVIDIA CUDA ≈ 7 GB perkiraan). Job `release` hanya bergantung pada `build-macos` dan `build-windows`; `windows-e2e` paralel (jaringan, ±8 menit). Status Windows = **Preview**: bukti otomatis di CI, belum ada uji manusia di PC nyata.

## 11. M7: rilis bundel tanpa prasyarat, v0.3.0 (kontrak)

**Tujuan:** pengguna cukup mengunduh satu berkas dan langsung memakai: tanpa Homebrew, Python, FFmpeg, atau winget. Dua varian per OS (**Standard** utama, **Full**), pemakaian ulang mulus dari v0.2.0 tanpa menggandakan disk, kontras Donut mode terang Windows diperbaiki, tombol 1 klik Quick Action Finder.

**Resolusi berlapis (macOS Swift, Windows C#, Python):** (1) Bundled, (2) App Data, (3) PATH sistem. `Runtime.bundled` / `Runtime.Bundled` menunjuk `Resources/bundled` (macOS) atau `bundled\` di samping exe (Windows); `PUTARANFILE_BUNDLED` menggantinya (tes). `binDirs`/`ExtraBinDirs` menaruh `bundled/bin` paling depan. `Runtime.engine(markers:)` memilih interpreter per pekerjaan (Python paket + `video-site`, lalu `.venv` v0.2.0, lalu venv checkout pengembang). `Runtime.environment` meneruskan `PUTARANFILE_HOME`, `PUTARANFILE_BUNDLED`, `PYTHONPYCACHEPREFIX` (bytecode ke App Data: paket tidak pernah ditulisi, segel codesign utuh), dan `SMART_REMBG_PYTHON` / `SMART_REMBG_SITE` ke launcher. `smart_rembg/models.py`: `search_dirs` = `SMART_REMBG_MODELS` (tunggal, tes) atau bundled → App Data → checkout; satu grup berkas (bobot + config MatAnyone) harus satu folder, ukuran persis; SHA256 dipin untuk ketiga berkas model (`download` menolak dan membuang berkas yang salah; `adopt_u2net` memakai `~/.u2net` hanya bila SHA256 penuh cocok, hard link).

**Setup sadar bundel:** `Setup.status` menandai baris `bundled` ("Siap Pakai (Bundled)"); `Setup.downloadBytes` = yang masih harus diunduh (0 untuk profil yang tercakup). `SetupRunner.run`: bila paket membawa Python, "engine belum ada" berarti Modul Video saja (`installVideoModule`: `pip --target video-site.part`, lock video lalu PyTorch `--no-deps`, rename setelah sukses); tanpa Python paket, alur v0.2.0 (venv) tetap jalan. Quick Setup: profil yang tercakup tampil **Siap Pakai (Bundled)**, tombol utama **Mulai Pakai**.

**Duplikat:** `Storage.duplicates` membandingkan App Data dengan `manifest.json`: model (SHA256), folder filee (digest `path|ukuran`), `.venv` v0.2.0 (dicakup Python paket; venv ber-PyTorch bertahan selama paket tanpa PyTorch). Ditawarkan (banner di tab Utama, tombol di Penyimpanan), dihapus hanya di dalam Runtime Home lewat `guardedRemove`. Pengaturan (`UserDefaults`/`settings.json`), riwayat (`recent.json`) dan urutan adaptif Donut tidak berada di folder yang dihapus.

**Packaging (CI):** `scripts/bundle-runtime.sh` (macOS) dan `windows/scripts/bundle-runtime.ps1` merakit `bundled/` dari unduhan ber-SHA256 terpin: python-build-standalone 3.12.16 (`20261201`, `install_only_stripped`), ffmpeg statis 9.1 (macOS: martin-riedl.de arm64; Windows: Gyan essentials), filee 2.5.0, BiRefNet (+ MatAnyone untuk Full, daftar 58 berkas di `scripts/matanyone-files.txt`, satu daftar dengan `Setup.matanyoneFiles`, dijaga tes). pip memasang LANGSUNG ke Python standalone (venv tidak relokatabel), `--only-binary=:all:`, `--no-cache-dir`; Windows memasang `onnxruntime-directml` (NVIDIA, AMD, Intel, CPU; satu paket) dan PyTorch CPU. Pemangkasan: `__pycache__`, `*.pyc`, folder `tests`/`docs`, header `.h/.hpp/.cuh`, `torch/include`, bagian Python yang tidak dipakai (test, idlelib, tkinter, ensurepip, config), skrip entry-point; smoke test import dengan `-I -B`; build gagal bila bytecode kembali. `scripts/make-dmg.sh [out] [standard|full|none]` (UDIF **ULFO**/LZFSE), `release.yml`: `package-macos` dan `package-windows` (matriks standard/full), gerbang ukuran `< 2 GiB` (`LIMIT_BYTES` = 2.147.483.647): Standard yang melebihi = gagal, Full yang melebihi = tidak diunggah, tanpa split-archive, ukuran terukur ke catatan rilis. Bukti tanpa prasyarat di CI: macOS `PATH=/usr/bin:/bin` + App Data kosong pada `.dmg` yang di-mount (doctor, foto nyata, filee, ffmpeg, `RealBundleTests`); Windows `PATH`=System32 saja pada zip yang diekstrak (`WindowsBundledE2E`: status, doctor, foto, konversi, kompres; Full: video + batal tanpa proses sisa).

**Windows kontras terang:** `DonutView`: tinta gelap + halo putih, garis tepi gelap per irisan, rim gelap, badan sedikit lebih terisi (alpha ~0,12) tanpa membuat kaca buram.

**Di luar scope M7:** algoritma `photo.py`/`video.py` (tidak disentuh), notarisasi/Authenticode, auto-update, split-archive, uji manusia di PC Windows.

## 12. M8: Control Center, login senyap, pintasan bebas bentrok, kontras Windows terang, v0.4.0 (kontrak)

**Tujuan:** jendela pengaturan desktop di kedua OS tanpa mengorbankan Popover/tray, mulai senyap saat login (0% CPU idle, tanpa jendela), tombol seret dan tombol flip yang bisa diganti (Option+Tab pengguna tidak boleh bentrok), dan Donut mode terang Windows yang tajam. Arsitektur tanpa prasyarat dan keempat unduhan `< 2 GiB` tidak berubah. `tools/smart-rembg/` tidak disentuh.

**Model bersama (satu kontrak, dua bahasa):** `Sources/DonutCore/Preferences.swift` + `AppSettings.swift` (macOS) dan `windows/PutaranFile.Core/Preferences.cs` + `Settings.cs` (Windows) memuat: `launchAtLogin`, `openWindowOnManualLaunch` (bawaan true), `showInDock` (macOS), `closeWindowToTray` (true), `dragTriggerEnabled`, `dragModifier`, `flipKey`, `scrollToFlipEnabled`, `donutSize`, `glassClarity`, `accent`, `appearance`, dan `layout` (`DonutLayout`). Semua kunci baru berbawaan perilaku v0.3.0, jadi `UserDefaults`/`settings.json` lama terbaca utuh (tes migrasi memakai kunci persis v0.3.0). Windows: enum baru dibaca lewat `LenientEnums` (nilai tak dikenal = anggota pertama = bawaan, tetangganya tidak ikut ter-reset).

**Gestur:** `settings.triggers(with:)` (menahan lebih dari yang diminta tetap sah), `keyAction(code/vk)` (Esc = batal; hanya tombol flip terpilih yang membalik; **selain itu tidak ditangkap**, jadi `flipKey = none` tidak pernah menyentuh Tab), `wheelFlips` (`none` memaksa roda menyala), `flipWays` (teks caption Donut). `DragTrigger` (macOS) dan `DragHook` (Windows) membaca setelan di setiap event, tanpa pasang ulang hook.

**Peluncuran:** `LaunchMode`: `isBackground` (`--background`, atau Apple Event login item di macOS), `opensControlCenter` (`!background && openWindowOnManualLaunch`), `showsInDock`, `closeKeepsRunning`. Start dengan file (Quick Action, menu klik kanan) dan `--selftest` ikut senyap. Start manual kedua / klik Dock membuka jendela (`applicationShouldHandleReopen`, `SingleInstance.ShowToken`). Login: macOS `SMAppService.mainApp` (status sistem = kebenaran); Windows `LoginItem` menulis `HKCU\...\Run\PutaranFile = "<exe>" --background` lewat `IRegistry` (diuji dengan registri palsu), dan `Refresh` memperbaiki jalur bila app dipindah. Start `--background` kedua saat app sudah jalan keluar tanpa melakukan apa pun.

**Control Center:** enam halaman (Beranda, Umum, Pintasan & Gestur, Lingkaran Donut, Tampilan, Engine & Tentang) memakai ulang potongan Popover (drop zone, antrean, kartu setup, penyimpanan, Quick Setup pada start pertama), jadi keduanya tidak bisa berbeda. Pratinjau Donut memakai `DonutContent` (macOS) / `DonutView` (Windows) yang sama dengan Donut asli. Ukuran Donut: cincin 320 pt digambar normal lalu diskalakan (layer di macOS, `Viewbox` + piksel region di Windows). Windows membangun ulang halaman pada tiap perubahan, jadi slider ukuran menyimpan saat tarikan selesai.

**Kontras Donut terang Windows:** alas putih transparan (bukan tint gelap), scrim radial lembut di bawah tiap label, tepi irisan = garis gelap di atas garis putih, `Seimbang` menaikkan semuanya satu tingkat dan tint backdrop Acrylic; kaca tidak pernah buram solid. Diperiksa dari `windows-selftest-screens` (`donut_light_*`, `*_firm_*`).

**Bukti:** lihat `docs/HANDOFF.md` (v0.4.0).

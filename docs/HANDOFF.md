# HANDOFF — Milestone 5 selesai, menunggu konfirmasi sebelum Milestone 6 (Windows)

Tanggal: 2026-12-04 · App: **PutaranFile** (`app.putaranfile`, rilis publik pertama **v0.1.0**) · Repo: https://github.com/xvierpalopo/putaranfile (branch `main`).
Status: **M5 selesai** = app portabel untuk Mac lain, First-Run Setup, `.dmg` ringan, repo publik, GitHub Actions rilis. Berhenti di sini untuk konfirmasi Anda.
Baca juga `docs/PLAN.md` (§9 kontrak M5) dan `docs/GLOSSARY.md`. Catatan M1–M4 (Donut kontekstual, Kompres, audit `filee`, Quick Action) tetap berlaku dan ada di `docs/PLAN.md` serta riwayat git.

## 1. Yang berubah di M5
| Area | Sebelum | Sekarang |
|---|---|---|
| Lokasi tools | `Info.plist` menyimpan path absolut ke `tools/` di folder proyek | Tidak ada path absolut di mana pun. Runtime di `~/Library/Application Support/PutaranFile/` (`Runtime.home`), skrip Python di `PutaranFile.app/Contents/Resources/smart-rembg/` |
| Pencarian tool | `PUTARANFILE_TOOLS` → Info.plist → `Resources/tools` → `tools/` di atas biner/cwd | `PUTARANFILE_TOOLS` → `Runtime.home` → (hanya saat `swift run`/`swift test`, bukan `.app`, tanpa `PUTARANFILE_HOME`) `tools/` repo |
| `ffmpeg` / Python | `/opt/homebrew/bin/ffmpeg` tertulis di kode; wrapper menambah PATH sendiri | `Runtime.find`: `PUTARANFILE_FFMPEG`/`_PYTHON` → `home/bin` → `/opt/homebrew/bin` → `/usr/local/bin` (+ lokasi `python@3.12` Homebrew dan python.org). Semua Sidecar dijalankan dengan `PATH` yang sudah dilengkapi (`Runtime.environment`), karena app dari Finder hanya punya `/usr/bin:/bin:/usr/sbin:/sbin` |
| Setup | manual (`tools/` sudah ada di mesin pengembang) | **Kartu "Siapkan PutaranFile"** di Popover + `PutaranFile --doctor` / `--setup`. Lima baris status (filee, ffmpeg, Python 3.12, Mesin AI, Model AI), tombol **Siapkan Engine** (progress nyata + Batal), perintah `brew install …` yang bisa disalin untuk ffmpeg/Python |
| Distribusi | `scripts/bundle.sh` ke `/Applications` | + `scripts/make-dmg.sh` (`hdiutil`), `.github/workflows/release.yml`, repo publik |
| Dipertahankan | | Bundle id `app.putaranfile`, **tanpa `NSServices`** di Info.plist, Quick Action `open -g -b app.putaranfile "$@"` (`scripts/install-quick-action.sh` tidak diubah) |

Algoritma matting (`photo.py`, `video.py`) dan seluruh kode Python tidak disentuh. Keputusan tambahan saya yang perlu Anda ketahui:
- **MatAnyone diunduh file per file** (58 file kecil, ±0,3 MB, di commit terpin `e5ddc53…`) dari repo penulisnya, bukan tarball: tarball commit itu ±70 MB berisi video demo. Daftar file ada di `Setup.matanyoneFiles`. Teks lisensi S-Lab ikut terunduh.
- **`tools/smart-rembg/tests/fixtures/` tidak di-commit** (foto `headphones_src.jpg`): lisensinya tidak tercatat di mana pun, dan repo ini publik. Tes Python butuh foto itu (atau `SMART_REMBG_TEST_PHOTO=<foto>`).
- **Identitas commit** repo ini disetel lokal ke `xvierpalopo` + alamat `noreply` GitHub, supaya email pribadi dari konfigurasi git global tidak masuk riwayat publik.

## 2. Perilaku Setup (kontrak singkat)
- Urutan: filee (curl resumable `-C -`, **SHA256 dipin di kode** harus cocok sebelum diekstrak; `install.sh`/`uninstall.sh` tidak pernah diekstrak; `lsregister -u` agar Filee.app tidak menjadi penyedia Services) → salin skrip → MatAnyone → `python3.12 -P -m venv` → `pip install --no-cache-dir -r requirements.lock.txt` (progress dari baris `Downloading` pip) → `smart-rembg setup` (model; progress dari ukuran folder) → `smart-rembg doctor`.
- Idempoten: tiap langkah memeriksa dulu. **Batal** = `killpg` seluruh process group (curl/pip/smart-rembg); yang tersisa hanya `.part` yang dilanjutkan pada percobaan berikut. Status "siap" memeriksa ukuran model persis dan folder kunci hasil pip, jadi tak ada setengah-pasang yang tampak lengkap.
- Cek disk: butuh ±3,6 GB bebas untuk semuanya, ditolak dengan pesan jelas bila kurang.
- Skrip di Application Support disegarkan otomatis saat app baru dibuka pertama kali (`SetupRunner.syncIfStale`, stempel versi). Symlink `smart-rembg` buatan pengembang tidak pernah ditulisi.
- Memperbarui `requirements.lock.txt` **tidak** membangun ulang venv yang sudah ada (`shortcut:`): hapus `…/PutaranFile/smart-rembg/.venv` lalu Siapkan Engine.

## 3. Rilis dan repo
**v0.1.0 sudah terbit**: https://github.com/xvierpalopo/putaranfile/releases/tag/v0.1.0 (`PutaranFile-macOS-arm64.dmg` 586 KB + `SHA256SUMS.txt`; tautan `releases/latest/download/…` di README diuji: unduhan cocok dengan checksum dan `hdiutil verify` VALID). Rilis berikutnya:
```
git tag v0.1.1 && git push origin v0.1.1     # memicu .github/workflows/release.yml (macos-15)
```
Workflow (`macos-15`, bukan `macos-14` seperti di rencana awal: GitHub menjawab "configuration 'macos-14-arm64-us-default' is not supported" pada 2026-12-04; app tetap menargetkan macOS 14+): `swift build -c release` → `swift test` (tes yang butuh model/filee/ffmpeg melewati dirinya sendiri) → `scripts/make-dmg.sh` → `SHA256SUMS.txt` → GitHub Release dengan `PutaranFile-macOS-arm64.dmg`. `workflow_dispatch` membangun dan mengunggah artefak tanpa membuat rilis. Versi app diambil dari nama tag. Tag memakai nomor `v0.1.0` karena ini rilis publik pertama (nomor 0.4.0 sebelumnya hanya label milestone internal).
Tata letak untuk M6: `Package.swift`, `Sources/`, `Tests/` tetap di akar (macOS); folder **`windows/`** dicadangkan di akar dan belum ada. `.gitignore` mengecualikan `.build/ dist/ *.dmg tools/filee/ tools/smart-rembg/{.venv,models,vendor,out}/ gambar/ docs/m2..m4/` dan fixture uji.

## 4. Pasang di mesin Anda sendiri (pemilik repo)
`/Applications/PutaranFile.app` buatan M4 **tidak saya ganti** dan masih menunjuk `tools/` lama di Info.plist. Untuk beralih ke build portabel tanpa mengunduh ulang 2 GB:
```
cd <folder proyek>
scripts/bundle.sh /Applications/PutaranFile.app
mkdir -p ~/Library/Application\ Support/PutaranFile
ln -s "$PWD/tools/smart-rembg" ~/Library/Application\ Support/PutaranFile/smart-rembg
ln -s "$PWD/tools/filee"       ~/Library/Application\ Support/PutaranFile/filee
/Applications/PutaranFile.app/Contents/MacOS/PutaranFile --doctor        # harus semua "ok"
```
(Atau biarkan Popover menyiapkannya dari nol.) Jangan simpan dua salinan `.app` yang terdaftar: `scripts/bundle.sh` mendaftarkan hasilnya ke LaunchServices kecuali `PUTARANFILE_REGISTER=0` (dipakai `make-dmg.sh`).

## 5. Hasil verifikasi (dijalankan sesi ini)
| Cek | Hasil |
|---|---|
| `swift build -c release` | lulus |
| `swift test` | **80 lulus**, 0 gagal (69 lama + 11 baru di `SetupTests`; yang butuh model asli/sweep dilewati tanpa env). Dengan runtime hasil Setup nyata (`PUTARANFILE_HOME=… PUTARANFILE_E2E=1`): doctor, foto → PNG RGBA, video sampai tahap matting lalu **cancel bersih (<3 dtk, 0 proses, 0 file sisa)**: 3 lulus |
| Tes portabilitas | `.app` (1,7 MB) dibangun ke `/tmp/PutaranFilePortable/PutaranFile.app`, dijalankan dengan `env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin`, cwd `/`. `grep -rIl evanskano` di seluruh bundle: **kosong**; `strings` pada biner: **0** kemunculan; `Info.plist`: tanpa `PutaranFileTools`, **0 `NSServices`**. `--doctor` menemukan ffmpeg dan Python di `/opt/homebrew/bin` walau PATH minimal, dan tidak memakai `tools/` repo (home kosong → filee/Mesin AI/Model AI "MISSING", exit 3) |
| First-Run Setup nyata | Dari nol di `PUTARANFILE_HOME="…/Application Support/PutaranFile"` (path berspasi, env minimal): filee dilanjutkan dari unduhan parsial 130 MB lewat jaringan nyata + SHA256 cocok → skrip → 58 file MatAnyone → venv py3.12 → `pip install` lock (42 paket) → model (BiRefNet + MatAnyone) → `doctor`: **"Selesai: semua siap." exit 0**. Ukuran: filee 297 MB, venv 1,0 GB, model 1,0 GB, vendor 408 KB (total 2,3 GB); `.downloads` terhapus; `smart-rembg doctor` → `ok:true, mps:true`. Sekitar 20–25 menit di jaringan lambat mesin ini |
| Batal Setup | SIGINT saat `pip install` berjalan → pesan "Dibatalkan…", **exit 130**, 0 proses `curl`/`pip`/`PutaranFile` tersisa, venv hanya berisi `pip` (tidak ada paket setengah terpasang). Sebelumnya tes unit: SHA256 salah ditolak dan unduhan dibuang; MatAnyone dengan satu file hilang tidak dipublikasikan |
| Idle app dari salinan `/tmp` | `top` 4 sampel: **0,0 % CPU**, 32 MB, 6–7 thread, 0 proses anak |
| `scripts/make-dmg.sh` | `dist/PutaranFile-macOS-arm64.dmg` = **586 KB** (600.569 B); `hdiutil verify`: **VALID**; isi: `PutaranFile.app`, tautan `Applications`, `Install Quick Action.command` (+x); `codesign --verify --strict` pada `.app` di dalam image OK; tanpa path pribadi |
| Audit `git ls-files` | **61 file**, terbesar ±23 KB (kode); **0** file > 10 MB; **0** kemunculan `evanskano`/`/Users/`/email pribadi; **0** token/secret (pola `ghp_`, `AKIA`, kunci privat, `api_key`, `secret`, `password`…); 0 file dari `gambar/`, `models/`, `docs/m2..m4/`, `tools/filee/`, `.venv`, `vendor`, `out`, `*.dmg`, `dist/`, `.DS_Store` |
| Selftest | `SELFTEST OK` (home kosong, jadi kartu Setup tampil); tangkapan layar kartu hanya lokal |
| GitHub Actions (`workflow_dispatch`, run 47174221751) | **hijau dalam 1m32s** di `macos-15`: build release, `swift test` **80 tes lulus** (13 suite, tanpa model), `make-dmg.sh` (`.dmg` 588 KB, `hdiutil verify` VALID), `SHA256SUMS.txt`; artefak diunduh ulang dan `shasum -c` OK |


## 6. Belum diverifikasi / risiko (jujur)
- **Gatekeeper pada Mac lain**: build ad-hoc, tidak ternotarisasi. `xattr -cr` dan "Open Anyway" adalah jalur yang didokumentasikan di README; saya tidak punya Mac kedua untuk mencobanya. `Install Quick Action.command` dari `.dmg` yang berkarantina juga akan ditahan Gatekeeper pada klik ganda (buka dengan klik kanan → Open, atau `xattr -cr` pada `.dmg`/hasil salinannya).
- **Klik mouse nyata pada "Remove BG Pro" di Finder tetap belum terbukti** (dari M4); notifikasi macOS butuh izin Anda.
- Mac Intel tidak didukung (arm64 saja; torch `mps`). macOS < 14 tidak didukung.
- `requirements.lock.txt` adalah `pip freeze` dari venv pengembang: sudah terbukti terpasang dari nol di sesi ini, tetapi versi yang dipin bisa hilang dari PyPI suatu hari. `pip` yang dibatalkan dengan SIGTERM meninggalkan folder sementara di `$TMPDIR` (dibersihkan macOS).
- Unduhan GitHub dari jaringan Anda lambat (filee 143 MB ≈ 30 menit pada sesi ini, sementara PyPI/Hugging Face jauh lebih cepat); itu menentukan lama First-Run Setup di mesin ini.
- Disk bebas mesin ini ±7 GiB; ruang kerja Setup puncaknya ±3,6 GB.
- Sebelumnya tetap berlaku: MatAnyone = S-Lab, **non-komersial**; PDF hanya satu mode kompres; OGG tidak ada; `.doc/.rtf/.odt/.ppt/.odp` tanpa Donut; staging `.putaranfile-*` tertinggal bila app di-SIGKILL.

## 7. Struktur kode (tanpa dependency pihak ketiga)
```
Sources/DonutCore/
  Runtime.swift       # Runtime.home / environment / find / python / ffmpeg / installCommand / freeBytes
  Setup.swift         # EngineStatus, Setup.status, SetupRunner (filee, MatAnyone, venv, pip, model, doctor), EngineSetup (UI)
  Jobs.swift          # Sidecar.locate (urutan §1), runner membawa Runtime.environment
  (Contracts Donut Formats Compress Filee AppSettings ProcessRunner: sama seperti M4)
Sources/PutaranFile/
  SetupCLI.swift      # --doctor / --setup (Ctrl-C = batal bersih, exit 130)
  PopoverView.swift   # SetupCard (hanya tampil bila ada yang kurang atau Setup berjalan)
  main.swift          # perintah headless sebelum NSApplication
Tests/DonutCoreTests/SetupTests.swift   # 11 tes: PATH Finder, home, status (layout palsu sparse), filee SHA256, MatAnyone, skrip
scripts/bundle.sh  make-dmg.sh  install-quick-action.sh  pfdrive.swift
.github/workflows/release.yml
```

## 8. Menjalankan ulang
```
swift build -c release && swift test                                  # 80 tes; yang butuh model/filee/ffmpeg dilewati bila tidak ada
PUTARANFILE_E2E=1 PUTARANFILE_SWEEP=1 swift test                      # + model Remove BG asli + sweep 69 target
scripts/make-dmg.sh && hdiutil verify dist/PutaranFile-macOS-arm64.dmg
PUTARANFILE_HOME=/tmp/pf-home .build/release/PutaranFile --doctor     # simulasi "Mac baru" (home kosong, tanpa fallback repo)
PUTARANFILE_HOME=/tmp/pf-home .build/release/PutaranFile --setup      # pasang nyata ke home itu
(cd tools/smart-rembg && .venv/bin/python -P -m pytest -q)            # butuh fixture lokal (lihat §1)
```

## 9. Persiapan Milestone 6 (Windows Port) — belum dimulai
Yang bisa dipakai ulang apa adanya: kontrak NDJSON `smart-rembg` dan JSON `filee` (`docs/PLAN.md` §3), `tools/smart-rembg/` (Python), pembagian Side A/B dan tabel format (`docs/HANDOFF` M4 di riwayat git, `Formats.swift` sebagai sumber), aturan proses (satu proses anak per Job, batal = hentikan seluruh grup).
Yang harus dirancang ulang untuk Windows: UI Donut/Popover (AppKit + Metal tidak ada), pengemudi drag global, `ProcessRunner` (Job Object menggantikan process group), Quick Action → menu konteks Explorer, lokasi runtime (`%LOCALAPPDATA%\PutaranFile`), wrapper `smart-rembg` (`.venv\Scripts\python.exe`), `requirements` terpisah (torch CUDA/CPU, bukan `mps`; `hevc_videotoolbox` hanya macOS, jadi preset video Windows perlu penyesuaian), build `filee` untuk Windows (rilis resmi `Filee-2.5.0-win-Portable.zip` ada, dengan `SHA256SUMS`), dan job `build-windows` di workflow.
Catatan CI: runner `macos-15` memakai Swift 6.2.4; peringatan Node 20 dari `actions/checkout@v4` dan `upload-artifact@v4` hanya informasi.
Keputusan yang saya butuhkan dari Anda sebelum M6: (1) tumpukan UI Windows (usulan: .NET 8 + WinUI 3 / WPF karena `filee` sendiri .NET, atau Swift-on-Windows bila ingin berbagi `DonutCore`), (2) apakah fitur video (MatAnyone, non-komersial) ikut di Windows, (3) target GPU (CUDA vs CPU-only untuk rilis pertama), (4) apakah rilis Windows ditandatangani (Authenticode) atau unsigned seperti macOS.

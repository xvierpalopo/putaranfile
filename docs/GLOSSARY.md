# GLOSSARY

Satu istilah = satu arti. Nama kode, file, dan chat wajib memakai istilah ini.

| Istilah | Arti |
|---|---|
| **App** | Aplikasi macOS native (nama final: Display Name `PutaranFile`, identifier/CLI `putaranfile`, bundle id `app.putaranfile`). |
| **Donut** | Panel melayang transparan berbentuk cincin di kursor, berisi **Slice**. Muncul saat Option + drag file. |
| **Slice** | Satu irisan Donut = satu **Action**. |
| **Side** | Salah satu dari 2 sisi Donut (A = prioritas: Remove BG + format teratas; B = format lain). Ganti via Tab / scroll wheel (flip). |
| **Action** | Hal yang dijalankan sebuah Slice: `convert(<format>)`, `removeBG(photo\|video)`, `compress`, `merge`, `zip`. |
| **Job** | Satu eksekusi Action pada satu atau lebih file. Punya id, state, progress, dan bisa dibatalkan. |
| **Sidecar** | Proses eksternal efemeral yang menjalankan Job: `smart-rembg` (Python) atau `filee` (CLI). Hidup hanya selama Job aktif. |
| **ProcessRunner** | Satu-satunya modul Swift yang memulai/menghentikan Sidecar (process group, cancel bersih). |
| **filee** | CLI resmi KnifeLemon/Filee (v2.5.0+). Engine konversi 263+ format. Tidak ditulis ulang. |
| **smart-rembg** | CLI Python di `tools/smart-rembg/`. Subcommand `photo`, `video`, `doctor`, `setup`. |
| **Event** | Satu baris NDJSON dari `smart-rembg` (`start`/`progress`/`done`/`error`/`cancelled`). |
| **Drop Zone** | Area drag-drop di popover Menu Bar. |
| **Recent** | Daftar hasil Job terakhir (maks. 20, tersimpan lokal). |
| **Quick Action** | Item klik-kanan Finder (workflow di `~/Library/Services`) yang mengirim file ke App lewat URL scheme `putaranfile://`. |
| **Pengaturan** | Tab di Popover: Ketajaman Potongan (**Edge mode**), Format Video Remove BG, Tingkat Kompresi, Lokasi Output. Tersimpan di `UserDefaults`; tidak mengubah alur drag satu langkah. Tipe Swift: `AppSettings`. |
| **Edge mode** | `halus` / `standar` / `ketat`: seberapa rapat potongan Remove BG (`smart-rembg --edge-mode`). |
| **MP4 Green** | Preset video `mp4-greenscreen`: subjek di atas `#00FF00`, H.264 `yuv420p` `.mp4`, untuk chroma key. |
| **Staging** | Folder tersembunyi `.putaranfile-<id>` di tujuan; `filee` menulis ke sana, hanya hasil selesai dipindah keluar, selalu dihapus. |
| **Halo** | Tepi putih/terang sisa background pada cutout. Diukur lewat composite di atas hitam. |
| **ProRes 4444 / HEVC Alpha** | Dua keluaran video transparan: `.mov` `prores_ks` 4444 (kualitas) dan `.mov` `hevc_videotoolbox` dengan alpha (ringan). |
| **Kompres** | Action `compress`: versi lebih kecil dari satu file (foto, video, PDF, audio), selalu file baru `<nama>_compressed.<ext>`. Tidak pernah menimpa asli, dan tidak pernah menghasilkan file yang lebih besar dari asli. |
| **Tingkat Kompresi** | `ringan` / `seimbang` (bawaan) / `kuat`: satu setelan di Pengaturan yang dipakai Kompres saat seret 1 langkah. Artinya per mesin: JPG/WebP/HEIC kualitas 85/70/50, PNG lossless/256/64 warna, video H.264 CRF 20/26/32 (audio disalin), audio 256k/160k/96k. PDF satu mode saja. Tipe: `CompressLevel`. |
| **Engine** | Program yang menjalankan Job: `rembg` (smart-rembg), `filee`, `ffmpeg` (Kompres PNG/video/audio dan 720p), `zip` (`/usr/bin/zip`). Dipilih oleh `Job.engine`. |
| **Merge** | Action `merge`: beberapa PDF menjadi satu (`filee --preset merge-pdf`). Hanya muncul bila ≥2 PDF diseret. |
| **Extract** | Target `folder` dari kelas arsip: membuka arsip ke satu folder (diuji: ZIP dan 7Z). |
| **Kompres ZIP** | Action `zip`: folder atau pilihan campuran menjadi satu ZIP (`Arsip.zip` bila lebih dari satu item). |
| **Pin** | Slice yang selalu di depan Side A: Remove BG, Kompres, Merge, Kompres ZIP. Konversi menyusul, diurutkan oleh **Adaptive Ranking**. |
| **Adaptive Ranking** | Hitungan konversi yang dipilih per jenis file (`FormatUsage`, UserDefaults): target yang paling sering dipilih naik ke Side A; ukuran Side A tetap. |
| **Runtime Home** | `~/Library/Application Support/PutaranFile/` (`PUTARANFILE_HOME` menggantinya): tempat Setup memasang filee, venv, model, dan skrip. Bentuknya sama dengan `tools/` di repo. Tipe: `Runtime.home`. |
| **First-Run Setup** | Kartu "Siapkan PutaranFile" di Popover (dan `PutaranFile --setup`): cek lima komponen, tombol **Siapkan Engine**, progress, Batal. Tipe: `Setup`, `SetupRunner`, `EngineSetup`. |
| **Siapkan Engine** | Aksi yang mengunduh filee (SHA256), mesin AI (venv), dan model ke Runtime Home. Tidak memasang ffmpeg/Python (itu milik pengguna). |
| **Quick Setup** | Satu layar First-Run (macOS `QuickSetupView`, Windows `PopoverView.QuickSetup`): kartu perangkat/GPU, pilihan paket engine, empat pengaturan utama, tombol **Simpan & Siapkan Engine** / **Simpan & Lewati Dulu**. Tampil sekali (flag `hasCompletedOnboarding`), bisa dibuka ulang dari Pengaturan. |
| **Profile (paket engine)** | `core` (hanya filee + ffmpeg), `photo` (+ venv minimal, ONNX Runtime, BiRefNet; tanpa PyTorch), `full` (+ PyTorch, MatAnyone). Tipe: `StorageProfile` (Swift) / `StorageProfile` (C#). Nilai kawat = `smart-rembg setup --profile`. |
| **Device mode** | `auto` (akselerator terbaik yang ditemukan) atau `cpu` (tidak pernah memakai GPU). `smart-rembg --device`. Tipe: `DeviceMode`. |
| **Vendor** | `apple`, `nvidia`, `amd`, `intel`, `cpu`: hasil deteksi perangkat (`smart-rembg --detect-hardware`). GPU diskret mengalahkan terintegrasi. |
| **WebM Alpha** | Preset video `webm-alpha` (VP9 `yuva420p`, audio Opus, area `alpha == 0` hitam bersih): pengganti ringan HEVC Alpha di Windows. |
| **Job Object** | Win32 Job Object dengan `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`: Cancel/Exit/crash mematikan seluruh pohon proses anak (python, ffmpeg, filee). Tipe C#: `JobObject`, dipakai `ProcessRunner`. |
| **Kelola Penyimpanan** | Bagian Pengaturan: total ruang yang dipakai runtime (filee, model Foto, mesin Python, modul Video) dan tombol hapus Modul Video / Semua AI. Tipe: `Storage`. |
| **Preview** | Label jujur untuk build Windows v0.2.0: lulus tes dan e2e di CI Windows (CPU, tanpa GPU), tetapi belum diuji manusia di PC sungguhan. Checklist uji manual: `docs/HANDOFF.md` §5. |
| **windows-e2e** | Job CI dengan unduhan nyata (filee zip, pip, model) yang memasang `core` → `photo` → `full`, menjalankan foto dan video nyata, uji batal, dan mengukur disk tiap profil. Paralel dengan `release`, tidak menahannya. |

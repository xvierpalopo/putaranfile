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
| **Bundled** | Runtime yang dibawa paket aplikasi itu sendiri: `PutaranFile.app/Contents/Resources/bundled/` (macOS) dan `bundled\` di samping `PutaranFile.exe` (Windows). Bentuknya sama dengan `tools/`: `bin/` (ffmpeg, ffprobe statis), `filee/`, `python/` (python-build-standalone 3.12 + paket di site-packages), `smart-rembg/` (skrip, model, MatAnyone) dan `manifest.json`. Hanya-baca; tidak pernah ditulisi app. Tipe: `Runtime.bundled` / `Runtime.Bundled`. |
| **Lapisan (layer)** | Urutan pencarian tetap untuk setiap program dan model: (1) **Bundled**, (2) **App Data** (`Runtime.home`: sisa v0.2.0 dan unduhan di app seperti Modul Video), (3) **PATH sistem** (Homebrew, winget). Tidak ada yang diunduh atau disimpan dua kali bila lapisan di atasnya sudah punya. |
| **App Data** | Nama lain **Runtime Home** di sisi pengguna: `~/Library/Application Support/PutaranFile` / `%LOCALAPPDATA%\PutaranFile`. Berisi pengaturan, riwayat, Modul Video, dan (setelah upgrade) sisa v0.2.0. |
| **Standard / Full** | Dua varian unduhan per OS. **Standard** (unduhan utama): konversi, kompres, Remove BG foto langsung jalan; Modul Video 1 klik di app. **Full**: ditambah PyTorch + MatAnyone, video juga langsung jalan. Berkas: `PutaranFile-macOS-arm64[-Full].dmg`, `PutaranFile-Windows-x64[-Full].zip`. Varian Full yang `>= 2,0 GiB` tidak diunggah (batas GitHub Releases), ukuran terukurnya dicatat. |
| **Siap Pakai (Bundled)** | Status baris Quick Setup/kartu Setup bila bagian itu sudah ada di paket (tipe `EngineItem.bundled`). Bila seluruh profil terpilih begitu, tombol utama Quick Setup menjadi **Mulai Pakai** (tanpa unduhan). |
| **Modul Video** | PyTorch + dependensi MatAnyone + bobotnya, dipasang 1 klik ke `video-site/` (App Data) di atas Python paket Standard (`pip --target video-site.part`, di-rename setelah selesai). `video-site` ada di depan `PYTHONPATH`, jadi wheel CUDA di sana menimpa PyTorch CPU bawaan Full. Tipe: `Runtime.videoSite`, `SetupRunner.installVideoModule`. |
| **Upgrade Video ke Akselerasi CUDA** | Tombol opsional Windows + NVIDIA: memasang PyTorch CUDA ke `video-site` (`SetupRunner.UpgradeVideoToCudaAsync`). |
| **EnginePython** | Interpreter yang dipilih untuk satu pekerjaan: yang pertama (urutan lapisan) yang punya semua folder penanda (`onnxruntime`, `pymatting`, `cv2`, + `torch` untuk video). Foto bisa jalan di Python paket sementara video di venv v0.2.0. Tipe: `Runtime.engine(markers:)`; dilewatkan ke smart-rembg lewat `SMART_REMBG_PYTHON` dan `SMART_REMBG_SITE`. |
| **Manifest** | `bundled/manifest.json` (ditulis `scripts/make-manifest.py` saat packaging): ukuran + SHA256 berkas besar (model, ffmpeg, filee-cli) dan `trees.filee` (digest daftar `path|ukuran` folder filee). Dasar deteksi duplikat. |
| **Salinan ganda (Duplicate)** | Berkas/folder di App Data yang identik dengan yang ada di Bundled (SHA256 sama, atau digest folder filee sama, atau venv v0.2.0 yang sudah dicakup Python paket). Dideteksi saat start (hash di-cache di `.hash-cache.json`) dan di Penyimpanan; **ditawarkan** untuk dibersihkan, tidak pernah dihapus otomatis. Tipe: `Storage.duplicates` / `Storage.Duplicates`. |
| **Reuse `~/.u2net`** | `smart-rembg setup` memakai `BiRefNet-general*.onnx` milik rembg di `~/.u2net` bila ukuran persis dan SHA256 penuh cocok (hard link, tanpa salinan kedua) alih-alih mengunduh 972 MB. |
| **Quick Action Finder (tombol)** | Tombol **Pasang Quick Action Finder** (Quick Setup dan Pengaturan, macOS): menulis `Remove BG Pro.workflow` ke `~/Library/Services` (isi sama dengan `scripts/install-quick-action.sh`; skrip `open -g -b app.putaranfile "$@"`) lalu membuka System Settings › Extensions › Finder. Tipe: `QuickAction`. |
| **Control Center** | Jendela desktop v0.4.0 (macOS SwiftUI `ControlCenterView`, Windows WPF `ControlCenterView`) dengan sidebar dan enam halaman: Beranda, Umum, Pintasan & Gestur, Lingkaran Donut, Tampilan, Engine & Tentang. Popover/tray tetap ada untuk akses cepat; tombol **Buka Pengaturan Lengkap…** membuka jendela ini. Menutupnya hanya menyembunyikan (`closeWindowToTray`). |
| **Background launch (mode senyap)** | Start tanpa jendela: hanya ikon Menu Bar/tray, Donut aktif, 0% CPU idle. Pemicunya `--background` (Windows: nilai `HKCU\...\Run`), atau Apple Event login item (macOS `SMAppService.mainApp` tidak bisa membawa argumen). Start manual membuka Control Center bila `openWindowOnManualLaunch`; start dengan file (Quick Action, menu klik kanan) juga senyap. Tipe: `LaunchMode`. |
| **Launch at Login (Jalankan saat login)** | Setelan `launchAtLogin`: macOS `SMAppService.mainApp`, Windows satu nilai `PutaranFile` di `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` berisi `"<exe>" --background` (tanpa Admin). Kebenarannya sistem/registry, bukan salinan di setelan. Tipe Windows: `LoginItem`. |
| **Drag Modifier** | Tombol yang ditahan sambil menyeret file untuk membuka Donut. macOS: `option` (bawaan), `control`, `shift`, `command`, `controlOption`; Windows: `Ctrl` (bawaan), `Alt`, `Shift`, `CtrlAlt`. Menahan lebih dari yang diminta tetap sah. `dragTriggerEnabled` mematikan pemicunya. |
| **Flip Key** | Tombol pembalik Side A/B saat Donut terbuka: `tab` (bawaan), `space`, `e`, atau `none` (hanya roda scroll). Dengan `none`, Tab tidak pernah ditangkap atau ditelan, jadi Option/Alt+Tab tetap mengganti jendela; roda scroll tidak bisa dimatikan (`wheelFlips`). Esc selalu membatalkan. |
| **Donut Layout** | Urutan dan saklar Slice per **Donut Category** (Foto, Video, PDF, Dokumen, Audio, Arsip; spreadsheet, presentasi, dan teks masuk Dokumen), disimpan per id Slice (`Slice.id`) sehingga bertahan saat **Adaptive Ranking** memindahkan format antar sisi. Satu sisi tidak pernah bisa kosong; pilihan campuran/folder mengabaikannya. Reset per kategori atau semua. Tipe: `DonutLayout`, `DonutCategory`. |
| **Donut Size / Glass Clarity** | `donutSize`: `kecil` 0,85 / `normal` 1 / `besar` 1,25 (cincin digambar normal lalu diskalakan utuh). `glassClarity`: `bening` (bawaan, kaca setipis mungkin) atau `seimbang` (kontras tinggi: tinta, halo, dan alas label dinaikkan satu tingkat; kaca tidak pernah buram solid). |
| **Accent / Appearance** | `accentColor`: `navy` (bawaan), `mono`, `biru`, `ungu`, `hijau`, dengan dua nilai RGB (jendela terang/gelap). `appearance`: `sistem` / `terang` / `gelap`, berlaku untuk jendela, Popover, dan Donut. |

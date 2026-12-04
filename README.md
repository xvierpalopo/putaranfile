# PutaranFile

**PutaranFile** — Lempar ke lingkaran, beres.

Awalnya kesel aja sih lihat remove BG gratis di web sekarang udah hampir gak ada (kalau ada pun resolusinya disunat), sementara bawaan Mac juga masih *elek* dan belum bisa buat video. Jadinya sekalian aja dibikin aplikasi sendiri ditambah berbagai fitur konversi dan kompresi biar ngemudahin kerjaan harian parah.

Yang paling utama: **hemat daya (0% CPU pas idle), 100% lokal, dan gratis.**

<p>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Download macOS (Apple Silicon .dmg)" src="https://img.shields.io/badge/%E2%AC%87%20Download%20macOS-Apple%20Silicon%20.dmg-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Download Windows (x64 Preview .zip)" src="https://img.shields.io/badge/%E2%AC%87%20Download%20Windows-x64%20Preview%20.zip-0078D4?style=for-the-badge&logo=windows&logoColor=white"></a>
</p>

<sub>Semuanya ada di halaman rilis, lengkap dengan `SHA256SUMS.txt`. Belum ditandatangani, jadi baca dulu bagian [Pasang di macOS](#pasang-di-macos) / [Windows](#pasang-di-windows-preview) biar gak kaget sama peringatan Gatekeeper atau SmartScreen.</sub>

## Mau unduh yang mana?

Gak perlu install Homebrew, Python, atau FFmpeg manual lagi. Python 3.12, FFmpeg, `filee`, dan model Remove BG foto sudah ada di dalam paket (dicek SHA256 waktu dirakit), dan semuanya jalan 100% offline. Upgrade dari versi lama juga mulus: pengaturan, riwayat, dan urutan Donut-mu tetap, dan file yang sama gak disimpan dua kali di disk.

### Download Utama (Standard): Konversi, Kompres & Remove BG Foto langsung jalan

Konversi 270 format, Kompres, dan Remove BG Foto jalan begitu app dibuka (di Windows: NVIDIA, AMD, Intel, atau CPU saja). Remove BG Video tinggal **1 klik** di dalam app: unduh sekali (PyTorch dan MatAnyone: ±0,6 GB di Mac, ±1,5 GB di Windows).

| | Berkas | Ukuran |
|---|---|---|
| macOS (Apple Silicon) | [`PutaranFile-macOS-arm64.dmg`](https://github.com/xvierpalopo/putaranfile/releases/latest) | 1,10 GiB |
| Windows x64 (Preview) | [`PutaranFile-Windows-x64.zip`](https://github.com/xvierpalopo/putaranfile/releases/latest) | 1,20 GiB |

### Download Full Offline: ditambah Remove BG Video langsung jalan

PyTorch dan MatAnyone ikut di dalam, jadi video juga jalan tanpa unduhan tambahan.

| | Berkas | Ukuran |
|---|---|---|
| macOS (Apple Silicon) | [`PutaranFile-macOS-arm64-Full.dmg`](https://github.com/xvierpalopo/putaranfile/releases/latest) | 1,29 GiB |
| Windows x64 (Preview) | [`PutaranFile-Windows-x64-Full.zip`](https://github.com/xvierpalopo/putaranfile/releases/latest) | 1,42 GiB |

Keempat berkas ada di bawah batas 2 GiB per file di GitHub Releases, jadi gak ada yang dipecah jadi beberapa bagian. Checksum-nya ada di `SHA256SUMS.txt` di halaman rilis.

## Cara pakainya

Tahan **⌥ Option** (Mac) atau **Ctrl** (Windows, bawaannya; bisa diganti di Pintasan & Gestur) sambil seret file. Lingkaran kaca muncul di kursor; lepas file di irisan yang kamu mau. Selesai, hasilnya jadi file baru di sebelah aslinya (aslinya gak pernah ditimpa).

## Fitur

- **Lingkaran Liquid Glass di kursor** — kaca buram dengan tepi yang memantulkan cahaya, muncul cuma saat kamu lagi menyeret file.
- **Rekomendasi format otomatis (Side A/B)** — irisan menyesuaikan jenis file (foto, video, PDF, dokumen, tabel, audio, arsip). Format yang paling sering kamu pilih naik ke Side A; Tab atau scroll membalik ke Side B.
- **Kompres 3 level** — Ringan / Seimbang / Kuat, buat foto, video, audio, dan PDF. Hasilnya gak pernah lebih besar dari aslinya.
- **Remove BG foto & video, tanpa white halo** — BiRefNet buat nemuin subjek, dekontaminasi warna di tepinya biar gak ada garis putih sisa background. Video keluar sebagai HEVC Alpha (macOS), WebM VP9 Alpha (Windows), ProRes 4444, atau MP4 green screen.
- **Quick Setup di awal** — kalau semuanya sudah ada di dalam paket, barisnya langsung bertanda **Siap Pakai (Bundled)**: tinggal cek pengaturan bawaan (kompresi, format video, ketajaman, lokasi output) lalu **Mulai Pakai**. Bisa dibuka lagi dari Pengaturan.
- **Jendela pengaturan, login senyap, pintasan bebas bentrok (v0.4.0)** — dibuka manual, app menampilkan jendela dengan enam halaman. **Jalankan saat login** menaikkan app diam-diam: cuma ikon di Menu Bar atau tray, Donut langsung siap. Tombol penahan seret dan tombol balik sisi bisa diganti, termasuk **scroll saja**, jadi Option+Tab buat pindah jendela gak ketabrak.
- **0% CPU pas idle** — gak ada daemon. Proses AI cuma hidup selama kerjaan jalan, dan Batal berarti langsung berhenti beserta semua proses anaknya.
- Plus: Merge PDF, Kompres ZIP, Extract arsip, 720p, dan klik kanan **Remove BG Pro** dari Finder atau Explorer.

## Profil Penyimpanan Modular

Gak semua orang butuh AI 2 GB. Pilih sesuai kebutuhan di Quick Setup; bisa naik atau turun nanti dari **Pengaturan → Penyimpanan**. Angka di bawah adalah ukuran yang beneran terpakai di disk setelah dipasang dari nol (`pip --no-cache-dir`, unduhan sementara sudah dibuang). Paket Standard sudah membawa `core` dan `photo` di dalam app, dan Full membawa ketiganya; yang kamu unduh belakangan (Modul Video) masuk ke folder data.

| Profil | Isi | macOS | Windows (tanpa GPU) |
|---|---|---|---|
| **`core`** — Konversi saja | filee + ffmpeg. Tanpa Python, tanpa AI. | 297 MiB | 353 MiB |
| **`photo`** — + Remove BG Foto | + Python minimal, ONNX Runtime, BiRefNet. **Tanpa PyTorch.** | 1,71 GiB | 1,76 GiB |
| **`full`** — + Foto & Video | + PyTorch dan MatAnyone | 2,34 GiB | 3,19 GiB |

Catatan jujur: angka Windows diukur di mesin CI yang gak punya GPU, jadi pakai PyTorch versi CPU. Di PC NVIDIA, Modul Video versi CUDA lebih gede karena wheel PyTorch CUDA membawa library CUDA sendiri (kira-kira 7 GB untuk profil `full`, ini perkiraan, belum diukur). Paket Windows membawa PyTorch CPU; di PC NVIDIA ada tombol opsional **Upgrade Video ke Akselerasi CUDA**.

## Dukungan GPU & Video

Deteksi otomatis waktu Quick Setup, dan bisa dipaksa ke **CPU saja** kalau mau.

| Perangkat | Foto (BiRefNet) | Video (MatAnyone) | Encoder video |
|---|---|---|---|
| **Apple Silicon** | ONNX di CPU (hasil ukur kami: jauh lebih cepat daripada CoreML) | GPU lewat MPS | VideoToolbox / x264 |
| **NVIDIA** | `photo`: DirectML. `full`: CUDA | PyTorch CUDA | NVENC |
| **AMD** | DirectML, otomatis turun ke CPU kalau gagal | PyTorch CPU | AMF |
| **Intel** | DirectML, otomatis turun ke CPU kalau gagal | PyTorch CPU | Quick Sync |
| **CPU saja** | ONNX CPU | PyTorch CPU | x264 |

Kenapa `photo` di NVIDIA pakai DirectML, bukan CUDA? Karena ONNX Runtime versi CUDA butuh library CUDA dan cuDNN yang beratnya beberapa GB, sementara DirectML gak butuh unduhan tambahan. Kalau kamu pasang `full`, wheel PyTorch CUDA sudah membawa library itu, jadi baru di situ ONNX ikut pakai CUDA. Buat AMD dan Intel, video sengaja pakai PyTorch CPU: `torch-directml` dan ROCm di Windows masih rapuh dan gede, jadi lebih baik lambat tapi jalan.

Keluaran video transparan: **HEVC Alpha** (macOS saja), **WebM VP9 Alpha** (Windows), **ProRes 4444**, atau **MP4 H.264 green screen** (`#00FF00`).

## Pasang di macOS

Butuh macOS 14+ dan Mac Apple Silicon (Intel gak didukung).

1. Unduh `.dmg` (Standard atau Full), buka, lalu seret **PutaranFile** ke **Applications**.
2. Build ini ad-hoc *unsigned* (belum ternotarisasi Apple), jadi macOS menahannya waktu pertama dibuka. Pilih salah satu:
   ```sh
   xattr -cr /Applications/PutaranFile.app
   ```
   atau buka **Pengaturan Sistem → Privacy & Security**, gulir ke bawah, lalu klik **Open Anyway**.
3. Buka PutaranFile (ikon ⊚ muncul di menu bar). Kasih izin **Accessibility** kalau diminta, supaya Tab dan Esc jalan di luar Donut.
4. Quick Setup: semua baris sudah **Siap Pakai (Bundled)**, jadi tinggal **Mulai Pakai**. Mau Remove BG Video di paket Standard? Pilih paket **+ Foto & Video**, lalu **Simpan & Siapkan Engine** (unduh PyTorch dan MatAnyone sekali, ±0,6 GB, ada progress dan tombol Batal). Gak ada `brew install` yang perlu kamu ketik.
   Lewat Terminal: `/Applications/PutaranFile.app/Contents/MacOS/PutaranFile --doctor` (cek) atau `--setup` (pasang Modul Video).

### Klik kanan di Finder (opsional)

Di Quick Setup atau **Pengaturan**, klik **Pasang Quick Action Finder**: app memasang workflow **Remove BG Pro** ke `~/Library/Services` lalu membuka **Pengaturan Sistem → Extensions → Finder**, kamu tinggal centang. Setelah itu: klik kanan foto atau video → **Quick Actions → Remove BG Pro**. (Cara lama masih ada: `Install Quick Action.command` di dalam `.dmg`; cabut dengan `scripts/install-quick-action.sh --uninstall`.)

Data kerjamu (pengaturan, riwayat, Modul Video) ada di `~/Library/Application Support/PutaranFile/`. Runtime-nya ada di dalam app, jadi menghapus app + folder itu = beres.

### Upgrade dari v0.2.0

Cukup timpa app-nya. Pengaturan, riwayat, dan urutan favorit Donut tetap. Kalau v0.2.0 dulu mengunduh model, `filee`, atau mesin Python ke folder data dan paket baru sudah membawa yang identik (dicek SHA256), app memakai yang di dalam paket dan **menawarkan** membersihkan salinan lamanya (banner di tab Utama, tombol di **Pengaturan → Penyimpanan**). Gak pernah dihapus diam-diam. Kalau kamu sudah punya `BiRefNet-general.onnx` di `~/.u2net` (dari rembg) dan SHA256-nya cocok, itu dipakai juga, gak diunduh ulang.

## Pasang di Windows (Preview)

Butuh Windows 10 (1809+) atau 11, x64.

> **Status jujur:** ini build **Preview**. Dibuat dan diuji otomatis di CI Windows (tes unit, render layar, unduhan dan pekerjaan Remove BG nyata, dan uji tanpa prasyarat dari zip yang diekstrak), tapi belum dicoba di banyak PC sungguhan, dan GPU (CUDA/DirectML/NVENC/AMF/QSV) belum teruji karena runner CI gak punya GPU. Kalau ada yang aneh, bikin issue.

1. Unduh `PutaranFile-Windows-x64.zip` (Standard) atau `PutaranFile-Windows-x64-Full.zip`, ekstrak ke folder mana saja (biarkan folder `bundled` di samping `PutaranFile.exe`), jalankan `PutaranFile.exe` (ikonnya di area notifikasi, kadang di balik panah ^).
2. **SmartScreen:** build ini gak ditandatangani, jadi Windows bisa menampilkan "Windows protected your PC". Cocokkan SHA-256 zip dengan `SHA256SUMS.txt`, lalu **More info → Run anyway**. Atau klik kanan zip → **Properties → Unblock** sebelum diekstrak.
3. Quick Setup nampilin GPU yang terdeteksi dan semua bagian sudah **Siap Pakai (Bundled)**: **Mulai Pakai**. Gak ada `winget` yang perlu kamu jalankan. Remove BG Video di paket Standard: 1 klik (otomatis PyTorch CUDA di PC NVIDIA, CPU di AMD/Intel). Di paket Full ada tombol opsional **Upgrade Video ke Akselerasi CUDA** untuk PC NVIDIA.
4. Tahan **Ctrl** sambil seret file dari Explorer: lingkaran muncul di kursor. **Tab** atau roda mouse membalik sisi, **Esc** membatalkan.
5. Opsional: **Pengaturan → Pasang ke Menu** (atau `scripts\install-context-menu.ps1`) menambah klik kanan **Remove BG Pro (PutaranFile)** buat foto dan video, tanpa hak admin. Di Windows 11 letaknya di "Show more options".

Data kerjamu ada di `%LOCALAPPDATA%\PutaranFile`; runtime-nya di folder `bundled` di samping exe. Upgrade dari v0.2.0 sama seperti di macOS: yang kembar ditawarkan untuk dibersihkan, tidak dihapus otomatis.

## Lisensi

Kode PutaranFile: **MIT**. Komponen lain ikut di dalam paket rilis (folder `bundled`, dari sumber resminya, SHA256 dipin) atau diunduh app waktu kamu menambah Modul Video; masing-masing tetap pakai lisensinya sendiri:

| Komponen | Lisensi |
|---|---|
| Filee (konversi) | MIT |
| BiRefNet (Remove BG foto) | MIT |
| PyMatting (tepi bersih) | MIT |
| **MatAnyone (Remove BG video)** | **S-Lab License 1.0, hanya non-komersial** |
| FFmpeg (build statis, dipakai sebagai program terpisah) | GPL v3 sebagaimana dibangun (ada x264 dan kawan-kawan) |
| Python 3.12 (python-build-standalone) | PSF |

Jadi **Remove BG foto aman buat apa pun; Remove BG video cuma buat pemakaian non-komersial.** Paket **Full** membawa MatAnyone (kode dan bobotnya, tanpa diubah, dengan `LICENSE`-nya) di bawah lisensi non-komersial itu; paket Standard gak membawanya. Rinciannya ada di [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Bangun dari sumber

macOS: cukup Command Line Tools (tanpa Xcode). Windows: .NET 8 SDK.

```sh
swift build -c release                 # biner macOS
swift test                             # tes unit (yang butuh model/filee dilewati kalau gak ada)
scripts/make-dmg.sh                    # dist/PutaranFile-macOS-arm64.dmg (Standard, runtime ikut; unduh dan cek SHA256 dulu)
scripts/make-dmg.sh dist/x.dmg full    # + PyTorch dan MatAnyone;  `none` = build kecil tanpa runtime
dotnet test windows/PutaranFile.Windows.sln -c Release   # tes Windows
```

```
Package.swift  Sources/  Tests/       # app macOS (Swift Package: DonutCore + PutaranFile)
windows/                               # app Windows (.NET 8 + WPF): PutaranFile.Core, .Core.Tests, .App
tools/smart-rembg/                     # mesin Remove BG (Python); model dan Python datang dari paket atau Setup
scripts/                               # bundle.sh, bundle-runtime.sh, make-dmg.sh, make-manifest.py, install-quick-action.sh
windows/scripts/                       # bundle-runtime.ps1, install-context-menu.ps1
docs/                                  # PLAN, GLOSSARY, HANDOFF
```

Rilis dibuat otomatis oleh GitHub Actions waktu tag `v*.*.*` didorong (`.github/workflows/release.yml`).

---

## English summary

**PutaranFile** — *throw it into the ring, done.* A macOS menu-bar app and a Windows tray app (preview). Hold **⌥ (Mac) / Ctrl (Windows) and drag a file** and a Liquid Glass ring appears at your cursor with context-aware actions: convert formats, compress (3 levels), merge PDFs, and **offline AI background removal for photos and video with no white halo**. Free, 100% local, 0% CPU when idle.

- **Download:** [latest release](https://github.com/xvierpalopo/putaranfile/releases/latest). **Standard** (the main download): `PutaranFile-macOS-arm64.dmg` (macOS 14+, Apple Silicon) or `PutaranFile-Windows-x64.zip` (Windows 10/11 x64, preview): conversion, compression and photo background removal work out of the box, video is one click in the app. **Full** (`-Full`): video is inside too. Python, FFmpeg and `filee` are bundled: nothing else to install, fully offline. Neither is signed: on macOS run `xattr -cr /Applications/PutaranFile.app` or use *Open Anyway*; on Windows check `SHA256SUMS.txt`, then *More info → Run anyway*. Upgrading from v0.2.0 keeps your settings and history and does not keep two copies of the same files.
- **v0.4.0:** a Control Center window (six pages), a silent *Launch at Login* (menu bar / tray only, no window), and remappable drag modifier and flip key (including *scroll only*, so Option+Tab never collides), plus per-category Donut layout.
- **Quick Setup:** everything the package carries shows as *Siap Pakai (Bundled)*: review the defaults and press *Mulai Pakai*. GPU is auto-detected (Apple, NVIDIA, AMD, Intel, CPU); you can force CPU.
- **Licences:** MIT for this code. **Video background removal uses MatAnyone (S-Lab License 1.0), non-commercial only.** See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

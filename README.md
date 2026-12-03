# PutaranFile

**PutaranFile** — Lempar ke lingkaran, beres.

Awalnya kesel aja sih lihat remove BG gratis di web sekarang udah hampir gak ada (kalau ada pun resolusinya disunat), sementara bawaan Mac juga masih *elek* dan belum bisa buat video. Jadinya sekalian aja dibikin aplikasi sendiri ditambah berbagai fitur konversi dan kompresi biar ngemudahin kerjaan harian parah.

Yang paling utama: **hemat daya (0% CPU pas idle), 100% lokal, dan gratis.**

<p>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Download macOS (Apple Silicon .dmg)" src="https://img.shields.io/badge/%E2%AC%87%20Download%20macOS-Apple%20Silicon%20.dmg-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Download Windows (x64 Preview .zip)" src="https://img.shields.io/badge/%E2%AC%87%20Download%20Windows-x64%20Preview%20.zip-0078D4?style=for-the-badge&logo=windows&logoColor=white"></a>
</p>

<sub>Dua-duanya ada di halaman rilis, lengkap dengan `SHA256SUMS.txt`. Belum ditandatangani, jadi baca dulu bagian [Pasang di macOS](#pasang-di-macos) / [Windows](#pasang-di-windows-preview) biar gak kaget sama peringatan Gatekeeper atau SmartScreen.</sub>

## Cara pakainya

Tahan **⌥ Option** (Mac) atau **Ctrl** (Windows) sambil seret file. Lingkaran kaca muncul di kursor; lepas file di irisan yang kamu mau. Selesai, hasilnya jadi file baru di sebelah aslinya (aslinya gak pernah ditimpa).

## Fitur

- **Lingkaran Liquid Glass di kursor** — kaca buram dengan tepi yang memantulkan cahaya, muncul cuma saat kamu lagi menyeret file.
- **Rekomendasi format otomatis (Side A/B)** — irisan menyesuaikan jenis file (foto, video, PDF, dokumen, tabel, audio, arsip). Format yang paling sering kamu pilih naik ke Side A; Tab atau scroll membalik ke Side B.
- **Kompres 3 level** — Ringan / Seimbang / Kuat, buat foto, video, audio, dan PDF. Hasilnya gak pernah lebih besar dari aslinya.
- **Remove BG foto & video, tanpa white halo** — BiRefNet buat nemuin subjek, dekontaminasi warna di tepinya biar gak ada garis putih sisa background. Video keluar sebagai HEVC Alpha (macOS), WebM VP9 Alpha (Windows), ProRes 4444, atau MP4 green screen.
- **Quick Setup di awal** — pilih paket yang mau dipasang (cuma konversi, + foto, atau + video), cek GPU, atur kompresi dan lokasi output. Bisa dibuka lagi dari Pengaturan.
- **0% CPU pas idle** — gak ada daemon. Proses AI cuma hidup selama kerjaan jalan, dan Batal berarti langsung berhenti beserta semua proses anaknya.
- Plus: Merge PDF, Kompres ZIP, Extract arsip, 720p, dan klik kanan **Remove BG Pro** dari Finder atau Explorer.

## Profil Penyimpanan Modular

Gak semua orang butuh AI 2 GB. Pilih sesuai kebutuhan di Quick Setup; bisa naik atau turun nanti dari **Pengaturan → Penyimpanan**. Angka di bawah adalah ukuran yang beneran terpakai di disk setelah dipasang dari nol (`pip --no-cache-dir`, unduhan sementara sudah dibuang).

| Profil | Isi | macOS | Windows (tanpa GPU) |
|---|---|---|---|
| **`core`** — Konversi saja | filee + ffmpeg. Tanpa Python, tanpa AI. | 297 MiB | 353 MiB |
| **`photo`** — + Remove BG Foto | + Python minimal, ONNX Runtime, BiRefNet. **Tanpa PyTorch.** | 1,71 GiB | 1,76 GiB |
| **`full`** — + Foto & Video | + PyTorch dan MatAnyone | 2,34 GiB | 3,19 GiB |

Catatan jujur: angka Windows diukur di mesin CI yang gak punya GPU, jadi pakai PyTorch versi CPU. Di PC NVIDIA, profil `full` lebih gede karena wheel PyTorch CUDA membawa library CUDA sendiri (kira-kira 7 GB, ini perkiraan, belum diukur).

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

1. Unduh `.dmg`, buka, lalu seret **PutaranFile** ke **Applications**.
2. Build ini ad-hoc *unsigned* (belum ternotarisasi Apple), jadi macOS menahannya waktu pertama dibuka. Pilih salah satu:
   ```sh
   xattr -cr /Applications/PutaranFile.app
   ```
   atau buka **Pengaturan Sistem → Privacy & Security**, gulir ke bawah, lalu klik **Open Anyway**.
3. Buka PutaranFile (ikon ⊚ muncul di menu bar). Kasih izin **Accessibility** kalau diminta, supaya Tab dan Esc jalan di luar Donut.
4. Ikuti Quick Setup, lalu **Siapkan Engine**: app mengunduh `filee` (dicek SHA256), mesin AI, dan model. Ada progress dan tombol Batal, dan bisa dilanjutkan. `ffmpeg` dan Python 3.12 dipasang sendiri; kartunya ngasih perintah yang bisa disalin:
   ```sh
   brew install ffmpeg python@3.12
   ```
   Lewat Terminal: `/Applications/PutaranFile.app/Contents/MacOS/PutaranFile --doctor` (cek) atau `--setup` (pasang).

### Klik kanan di Finder (opsional)

Buka `Install Quick Action.command` dari dalam `.dmg` (karena `.dmg` berkarantina, klik kanan → **Open**, atau jalankan `xattr -cr` dulu). Lalu nyalakan **Remove BG Pro** di **Pengaturan Sistem → Extensions → Finder**. Setelah itu: klik kanan foto atau video → **Quick Actions → Remove BG Pro**. Cabut dengan `scripts/install-quick-action.sh --uninstall`.

Semua data kerja ada di `~/Library/Application Support/PutaranFile/`. Hapus folder itu dan app-nya, beres.

## Pasang di Windows (Preview)

Butuh Windows 10 (1809+) atau 11, x64.

> **Status jujur:** ini build **Preview**. Dibuat dan diuji otomatis di CI Windows (tes unit, render layar, unduhan dan pekerjaan Remove BG nyata), tapi belum dicoba di banyak PC sungguhan. Kalau ada yang aneh, bikin issue.

1. Unduh `PutaranFile-Windows-x64-Portable.zip`, ekstrak ke folder mana saja, jalankan `PutaranFile.exe` (ikonnya di area notifikasi, kadang di balik panah ^).
2. **SmartScreen:** build ini gak ditandatangani, jadi Windows bisa menampilkan "Windows protected your PC". Cocokkan SHA-256 zip dengan `SHA256SUMS.txt`, lalu **More info → Run anyway**. Atau klik kanan zip → **Properties → Unblock** sebelum diekstrak.
3. Quick Setup nampilin GPU yang terdeteksi dan paket yang disarankan. Profil `photo` dan `full` butuh Python 3.12 dan ffmpeg; kartunya ngasih perintah buat disalin:
   ```powershell
   winget install -e --id Python.Python.3.12 ; winget install -e --id Gyan.FFmpeg
   ```
4. Tahan **Ctrl** sambil seret file dari Explorer: lingkaran muncul di kursor. **Tab** atau roda mouse membalik sisi, **Esc** membatalkan.
5. Opsional: **Pengaturan → Pasang ke Menu** (atau `scripts\install-context-menu.ps1`) menambah klik kanan **Remove BG Pro (PutaranFile)** buat foto dan video, tanpa hak admin. Di Windows 11 letaknya di "Show more options".

Semua data kerja ada di `%LOCALAPPDATA%\PutaranFile`.

## Lisensi

Kode PutaranFile: **MIT**. Komponen lain diunduh ke komputer kamu waktu Setup, gak dibundel di `.dmg` atau `.zip`:

| Komponen | Lisensi |
|---|---|
| Filee (konversi) | MIT |
| BiRefNet (Remove BG foto) | MIT |
| PyMatting (tepi bersih) | MIT |
| **MatAnyone (Remove BG video)** | **S-Lab License 1.0, hanya non-komersial** |
| FFmpeg | LGPL/GPL, kamu pasang sendiri |

Jadi **Remove BG foto aman buat apa pun; Remove BG video cuma buat pemakaian non-komersial.** Rinciannya ada di [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Bangun dari sumber

macOS: cukup Command Line Tools (tanpa Xcode). Windows: .NET 8 SDK.

```sh
swift build -c release                 # biner macOS
swift test                             # tes unit (yang butuh model/filee dilewati kalau gak ada)
scripts/make-dmg.sh                    # dist/PutaranFile-macOS-arm64.dmg
dotnet test windows/PutaranFile.Windows.sln -c Release   # tes Windows
```

```
Package.swift  Sources/  Tests/       # app macOS (Swift Package: DonutCore + PutaranFile)
windows/                               # app Windows (.NET 8 + WPF): PutaranFile.Core, .Core.Tests, .App
tools/smart-rembg/                     # mesin Remove BG (Python); venv dan model dipasang oleh Setup
scripts/                               # bundle.sh, make-dmg.sh, install-quick-action.sh
docs/                                  # PLAN, GLOSSARY, HANDOFF
```

Rilis dibuat otomatis oleh GitHub Actions waktu tag `v*.*.*` didorong (`.github/workflows/release.yml`).

---

## English summary

**PutaranFile** — *throw it into the ring, done.* A macOS menu-bar app and a Windows tray app (preview). Hold **⌥ (Mac) / Ctrl (Windows) and drag a file** and a Liquid Glass ring appears at your cursor with context-aware actions: convert formats, compress (3 levels), merge PDFs, and **offline AI background removal for photos and video with no white halo**. Free, 100% local, 0% CPU when idle.

- **Download:** [latest release](https://github.com/xvierpalopo/putaranfile/releases/latest): `PutaranFile-macOS-arm64.dmg` (macOS 14+, Apple Silicon) or `PutaranFile-Windows-x64-Portable.zip` (Windows 10/11 x64, preview). Neither is signed: on macOS run `xattr -cr /Applications/PutaranFile.app` or use *Open Anyway*; on Windows check `SHA256SUMS.txt`, then *More info → Run anyway*.
- **Quick Setup:** pick `core` (convert only), `photo` (+ background removal) or `full` (+ video). GPU is auto-detected (Apple, NVIDIA, AMD, Intel, CPU); you can force CPU.
- **Licences:** MIT for this code. **Video background removal uses MatAnyone (S-Lab License 1.0), non-commercial only.** See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

<div align="center">

<img src="assets/macos/logo.png" alt="Logo PutaranFile" width="128" height="128">

# PutaranFile

**Lempar ke lingkaran, beres.**

Hapus latar foto dan video pakai AI lokal, kompres, dan konversi 270+ format langsung dari kursor. 100% offline, gratis, dan `0,0%` CPU saat diam.

<p>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Rilis terbaru" src="https://img.shields.io/github/v/release/xvierpalopo/putaranfile?style=flat-square&color=7D39EE&label=rilis"></a>
  <a href="https://github.com/xvierpalopo/putaranfile/actions/workflows/ci.yml"><img alt="Status tes otomatis" src="https://img.shields.io/github/actions/workflow/status/xvierpalopo/putaranfile/ci.yml?branch=main&style=flat-square&label=tes"></a>
  <img alt="macOS 14+ Apple Silicon" src="https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-111111?style=flat-square&logo=apple&logoColor=white">
  <img alt="Windows 10 dan 11 x64, Preview" src="https://img.shields.io/badge/Windows-10%20%7C%2011%20x64%20Preview-0078D4?style=flat-square">
  <img alt="Lisensi MIT" src="https://img.shields.io/badge/lisensi-MIT-7D39EE?style=flat-square">
  <img alt="100% offline" src="https://img.shields.io/badge/100%25-offline-7D39EE?style=flat-square">
  <img alt="CPU saat diam 0,0%" src="https://img.shields.io/badge/CPU%20diam-0%2C0%25-7D39EE?style=flat-square">
</p>

<p>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/latest"><img alt="Unduh untuk macOS (.dmg)" src="https://img.shields.io/badge/%E2%AC%87%20Unduh%20macOS%20v0.4.0-.dmg%20Apple%20Silicon-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://github.com/xvierpalopo/putaranfile/releases/tag/v0.3.0"><img alt="Unduh untuk Windows (.zip)" src="https://img.shields.io/badge/%E2%AC%87%20Unduh%20Windows%20v0.3.0-x64%20Beta%20.zip-0078D4?style=for-the-badge"></a>
</p>

<p>
  <a href="#mau-unduh-yang-mana">Unduh</a> ·
  <a href="#cara-pakai">Cara Pakai</a> ·
  <a href="#fitur-utama">Fitur</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="#bangun-dari-source">Bangun dari Source</a>
</p>

</div>

> [!IMPORTANT]
> Aplikasi ini belum ditandatangani (*unsigned*) dan belum ternotarisasi Apple. Waktu pertama dibuka, Gatekeeper di macOS atau SmartScreen di Windows akan menahannya dan menampilkan peringatan. Itu perilaku normal untuk build tanpa tanda tangan, bukan tanda file rusak. Cara membukanya ada di [Panduan pasang](#panduan-pasang). Cocokkan juga SHA-256 berkasnya dengan `SHA256SUMS.txt` sebelum dibuka. Build Windows masih berstatus Preview.

<div align="center">

<img src="docs/images/hero-donut.webp" alt="Lingkaran Donut Liquid Glass di atas beberapa file, dengan irisan Remove BG, Kompres, PDF, WEBP, dan PNG" width="760">
<br>
<sub>Lingkaran Donut (Liquid Glass) muncul di kursor waktu kamu menyeret file.</sub>

<br><br>

<img src="docs/images/control-center.webp" alt="Control Center PutaranFile dengan enam tab, halaman Lingkaran Donut dan pratinjaunya" width="800">
<br>
<sub>Control Center enam tab: atur isi irisan, pintasan, tampilan, dan engine di satu jendela.</sub>

</div>

Awalnya kesel aja sih lihat remove BG gratis di web sekarang udah hampir gak ada (kalau ada pun resolusinya disunat), sementara bawaan Mac juga masih *elek* dan belum bisa buat video. Jadinya sekalian aja dibikin aplikasi sendiri ditambah berbagai fitur konversi dan kompresi biar ngemudahin kerjaan harian parah.

## Mau unduh yang mana?

Python 3.12, FFmpeg, `filee`, dan model Remove BG foto sudah ada di dalam paket (SHA-256-nya dicek waktu dirakit), jadi gak perlu pasang Homebrew, Python, atau `winget`. Semuanya jalan offline. Beda kedua paket cuma satu: Remove BG video.

| | Standard (yang utama) | Full Offline |
|---|---|---|
| Konversi 270+ format dan Kompres | langsung jalan | langsung jalan |
| Remove BG foto | langsung jalan | langsung jalan |
| Remove BG video | 1 klik di dalam app, unduh sekali (PyTorch dan MatAnyone, ±0,6 GB di Mac, ±1,5 GB di Windows) | langsung jalan, PyTorch dan MatAnyone sudah ikut |
| macOS, Apple Silicon, **v0.4.0** (`.dmg`) | [`PutaranFile-macOS-arm64.dmg`](https://github.com/xvierpalopo/putaranfile/releases/latest/download/PutaranFile-macOS-arm64.dmg), 1,10 GiB | [`PutaranFile-macOS-arm64-Full.dmg`](https://github.com/xvierpalopo/putaranfile/releases/latest/download/PutaranFile-macOS-arm64-Full.dmg), 1,29 GiB |
| Windows x64, **v0.3.0 (Beta)** (`.zip`) | [`PutaranFile-Windows-x64.zip`](https://github.com/xvierpalopo/putaranfile/releases/download/v0.3.0/PutaranFile-Windows-x64.zip), 1,20 GiB | [`PutaranFile-Windows-x64-Full.zip`](https://github.com/xvierpalopo/putaranfile/releases/download/v0.3.0/PutaranFile-Windows-x64-Full.zip), 1,42 GiB |

Keempat berkas ada di bawah batas 2 GiB per file di GitHub Releases, jadi gak ada yang dipecah. Ukurannya diukur di rilis v0.3.0 (angka macOS v0.4.0 bisa beda tipis) dan bisa beda sedikit tiap kali CI membangun ulang.

Cek berkas yang kamu unduh dengan `SHA256SUMS.txt` dari halaman rilis yang sama:

```sh
shasum -a 256 PutaranFile-macOS-arm64.dmg          # macOS
```

```powershell
Get-FileHash .\PutaranFile-Windows-x64.zip -Algorithm SHA256   # Windows
```

> [!NOTE]
> Saat ini **macOS sudah di v0.4.0**, sedangkan **Windows masih di v0.3.0 (Beta)**. Versi Windows dikerjakan terpisah, jadi pembaruan v0.4.0 untuk Windows menyusul. Pengguna Windows tetap bisa memakai tautan v0.3.0 di tabel atas. Fitur v0.4.0 yang sedang disusul di Windows (pilihan ukuran video 7 preset, konfirmasi hapus dua tahap untuk paket engine, Remove BG yang mengikuti paket engine) tercatat di [`docs/WINDOWS-SYNC.md`](docs/WINDOWS-SYNC.md).

## Cara pakai

1. Tahan **⌥ Option** (macOS) atau **Shift** (Windows), lalu seret file dari Finder atau Explorer.
2. Lingkaran kaca muncul di kursor. **Tab** atau roda mouse membalik ke sisi B, **Esc** membatalkan.
3. Lepas file di irisan yang kamu mau.

Hasilnya jadi file baru di sebelah aslinya. File aslinya gak pernah ditimpa.

Tombol penahannya bisa diganti, dan ada beberapa cara lain membuka Donut. Semuanya diatur di tab **Pintasan & Gestur** di Control Center:

| Cara | macOS | Windows |
|---|---|---|
| Seret sambil menahan tombol | `⌥ Option` (bawaan) | `Shift` (bawaan sejak v0.4.0; v0.3.0 memakai `Ctrl`, yang di Explorer berarti salin) |
| Hold-to-Open | Seret lalu diam 450 ms, Donut terbuka tanpa tombol. Mati di awal, rentang 250 sampai 1000 ms | Sama |
| Klik tengah atau kanan | Pengganti klik kiri. Finder dan Explorer tidak menyeret file dengan tombol itu, jadi Donut memakai file yang sedang terpilih. macOS meminta izin Automation sekali | Sama |
| Pintasan global | `⌃⇧Space` membuka Donut untuk file yang terpilih | `Ctrl+Shift+Space` |
| Balik sisi A dan B | `Tab` atau scroll | `Tab` atau roda mouse |

Kalau kamu pakai `Option+Tab` buat pindah jendela, ubah tombol balik sisi ke **Tidak ada (Scroll saja)**. Dengan begitu `Tab` tidak pernah ditangkap PutaranFile dan `Option+Tab` jalan seperti biasa.

## Fitur utama

- **Lingkaran Liquid Glass di kursor.** Kaca buram dengan tepi yang memantulkan cahaya. Muncul cuma saat kamu menyeret file, dan pilihan kejernihannya bisa diatur.
- **Irisan menyesuaikan jenis file.** Foto, video, PDF, dokumen, tabel, audio, dan arsip punya irisan masing-masing. Format yang paling sering kamu pilih naik ke sisi A.
- **Remove BG foto dan video tanpa white halo.** BiRefNet menemukan subjeknya, lalu warna di tepinya didekontaminasi supaya gak ada garis putih sisa latar. Video keluar sebagai HEVC Alpha (macOS), WebM VP9 Alpha (Windows), ProRes 4444, atau MP4 green screen `#00FF00`.
- **Kompres tiga level**, Ringan, Seimbang, atau Kuat, untuk foto, video, audio, dan PDF. Hasilnya gak pernah lebih besar dari aslinya.
- **Merge PDF, Kompres ZIP, Extract arsip**, plus klik kanan **Remove BG Pro** dari Finder atau Explorer.
- **`0,0%` CPU saat diam.** Gak ada daemon. Proses AI cuma hidup selama kerjaan jalan, dan Batal menghentikannya beserta semua proses anaknya.
- **Login senyap.** **Jalankan saat login** menaikkan app tanpa jendela, hanya ikon di menu bar atau tray. Donut langsung siap.

<div align="center">

<img src="docs/images/engine-status.webp" alt="Tab Engine dan Tentang: perangkat, tiga paket engine, dan Status engine dengan lima baris bertanda siap" width="800">
<br>
<sub>Tab Engine &amp; Tentang: pilih paket engine dan lihat apa saja yang sudah terpasang.</sub>

</div>

### Control Center, enam tab

| Tab | Isinya |
|---|---|
| Beranda | Zona seret file, pintasan aktif, status engine dan GPU, daftar kerjaan |
| Umum | Jalankan saat login, perilaku jendela, lokasi hasil, tingkat kompresi, ketajaman potongan, ukuran video |
| Pintasan & Gestur | Tombol penahan, tombol mouse, Hold-to-Open, jarak seret, tombol balik sisi, pintasan global |
| Lingkaran Donut | Atur isi dan urutan irisan per jenis file, dengan pratinjau langsung, plus ukuran Donut |
| Tampilan | Mode terang atau gelap, warna aksen, kejernihan kaca |
| Engine & Tentang | Perangkat dan akselerasi, paket engine, status engine, penyimpanan, info aplikasi |

### Tiga paket engine

Gak semua orang butuh AI 2 GB. Pilih paketnya di **Engine & Tentang**, dan ganti kapan saja. Remove BG hanya muncul di Donut kalau paketnya mengizinkan dan engine-nya memang sudah terpasang, jadi tidak ada irisan yang berujung galat.

| Paket | Isi | Disk di macOS | Disk di Windows (tanpa GPU) |
|---|---|---|---|
| Konversi saja | filee dan FFmpeg, tanpa AI | 297 MiB | 353 MiB |
| + Remove BG Foto | Python, ONNX Runtime, BiRefNet | 1,71 GiB | 1,76 GiB |
| + Foto & Video | PyTorch dan MatAnyone | 2,34 GiB | 3,19 GiB |

Angka itu ukuran yang benar-benar terpakai di disk setelah dipasang dari nol. Kalau ada file AI hasil unduhan di disk, pindah ke paket yang lebih kecil tidak pernah menghapusnya diam-diam. Tahap pertama menawarkan menyimpannya (bisa balik tanpa unduh ulang) atau menghapusnya. Kalau kamu memilih hapus, tahap kedua menyebut ukuran persisnya dan menanyakan sekali lagi sebelum apa pun dihapus permanen.

### Ukuran video

Konversi dan kompres video punya tujuh pilihan ukuran: `Asli`, `1080p`, `720p`, `480p`, `360p`, `240p`, dan `144p`. Angkanya sisi pendek video, jadi video vertikal 1080x1920 di 720p jadi 720x1280. Rasio dijaga, video gak pernah diperbesar, dan sisi ganjil dibulatkan ke genap karena H.264, HEVC, dan VP9 menolak ukuran ganjil. Dari 240p ke bawah, audionya ikut dihemat supaya filenya benar-benar kecil.

## Panduan pasang

<details>
<summary><b>macOS: Gatekeeper menahan app waktu pertama dibuka</b></summary>

<br>

Butuh macOS 14+ dan Mac Apple Silicon. Mac Intel belum didukung.

1. Unduh `.dmg` (Standard atau Full), buka, lalu seret **PutaranFile** ke **Applications**.
2. Build ini ad-hoc *unsigned*, jadi macOS menahannya. Pilih salah satu cara:
   ```sh
   xattr -cr /Applications/PutaranFile.app
   ```
   atau buka **Pengaturan Sistem → Privacy & Security**, gulir ke bawah, lalu klik **Open Anyway**.
3. Buka PutaranFile. Ikon ⊚ muncul di menu bar. Kasih izin **Accessibility** kalau diminta, supaya Tab dan Esc jalan di luar Donut.
4. Kalau ada engine yang belum terpasang, Beranda menampilkan banner dengan tombol **Siapkan Engine** (ada progres dan tombol Batal). Untuk Remove BG video di paket Standard, pilih paket **+ Foto & Video** di Engine & Tentang lalu tekan tombol itu. Tidak ada `brew install` yang perlu kamu ketik.

Klik kanan di Finder (opsional): di tab **Umum**, pasang **Quick Action Finder**. App memasang workflow **Remove BG Pro** lalu membuka Pengaturan Sistem tempat kamu mencentangnya. Setelahnya, klik kanan foto atau video, pilih **Quick Actions → Remove BG Pro**.

Data kerjamu (pengaturan, riwayat, dan engine yang diunduh belakangan) ada di `~/Library/Application Support/PutaranFile/`. Runtime-nya ada di dalam app, jadi menghapus app dan folder itu sudah bersih.

Upgrade dari v0.2.0 cukup menimpa app. Pengaturan, riwayat, dan urutan Donut tetap. Salinan lama yang identik dengan isi paket baru **ditawarkan** untuk dibersihkan, tidak pernah dihapus diam-diam.

</details>

<details>
<summary><b>Windows: SmartScreen menahan app waktu pertama dibuka</b></summary>

<br>

Butuh Windows 10 (1809+) atau 11, x64. Ini build **Preview**: dibuat dan diuji otomatis di CI Windows (tes unit, render layar, unduhan dan pekerjaan Remove BG nyata, dan uji tanpa prasyarat dari zip yang diekstrak), tapi belum dicoba di banyak PC sungguhan. GPU (CUDA, DirectML, NVENC, AMF, QSV) belum teruji karena runner CI tidak punya GPU. Kalau ada yang aneh, bikin issue.

1. Unduh `PutaranFile-Windows-x64.zip` (Standard) atau `PutaranFile-Windows-x64-Full.zip`. Ekstrak ke folder mana saja, dan biarkan folder `bundled` di samping `PutaranFile.exe`.
2. Jalankan `PutaranFile.exe`. Build ini tidak ditandatangani, jadi Windows bisa menampilkan "Windows protected your PC". Cocokkan SHA-256 zip dengan `SHA256SUMS.txt`, lalu klik **More info → Run anyway**. Cara lain: klik kanan zip → **Properties → Unblock** sebelum diekstrak.
3. Ikonnya ada di area notifikasi, kadang di balik panah `^`.
4. Tahan **Shift** sambil seret file dari Explorer, dan lingkaran muncul di kursor.
5. Opsional: **Pengaturan → Pasang ke Menu** (atau `scripts\install-context-menu.ps1`) menambah klik kanan **Remove BG Pro (PutaranFile)** untuk foto dan video, tanpa hak admin. Di Windows 11 letaknya di "Show more options".

Data kerjamu ada di `%LOCALAPPDATA%\PutaranFile`, dan runtime-nya di folder `bundled` di samping exe. Upgrade dari v0.2.0 sama seperti di macOS: salinan kembar ditawarkan untuk dibersihkan, tidak dihapus otomatis.

</details>

## FAQ

<details>
<summary><b>Kenapa paket offline-nya sebesar itu?</b></summary>

<br>

Di dalamnya ada Python 3.12, FFmpeg, `filee`, dan model BiRefNet, yang sendirian saja hampir 1 GB. Paket Full menambah PyTorch dan MatAnyone. Semuanya ikut di dalam paket supaya bisa jalan tanpa internet. Setelah terpasang, ruang yang terpakai ada di tabel [Tiga paket engine](#tiga-paket-engine).

</details>

<details>
<summary><b>Apakah file saya dikirim ke internet?</b></summary>

<br>

Tidak. Semua pemrosesan terjadi di komputermu dan file-mu tidak pernah di-upload. Kode PutaranFile hanya membuka koneksi waktu kamu menekan **Siapkan Engine** (atau **Upgrade Video ke Akselerasi CUDA** di Windows), untuk mengunduh engine yang belum ada (`filee`, PyTorch, MatAnyone). Tidak ada akun dan tidak ada telemetri. Kodenya terbuka, silakan periksa sendiri.

</details>

<details>
<summary><b>Benarkah CPU-nya 0,0% saat diam? Baterai aman?</b></summary>

<br>

Saat diam, tidak ada proses latar, timer, atau loop gambar yang jalan. Donut hanya menggambar selama animasinya berjalan, lalu berhenti begitu ia diam atau disembunyikan. Proses AI hanya hidup selama ada kerjaan, dan Batal mematikannya beserta semua proses anaknya. Uji otomatis `PutaranFile --selftest` memeriksa ini. Waktu kami jalankan di Mac, Control Center yang terbuka dan tidak dipakai menghabiskan 1,4 ms CPU dalam 4 detik.

</details>

<details>
<summary><b>GPU apa yang dipakai?</b></summary>

<br>

Terdeteksi otomatis, dan bisa dipaksa ke **CPU saja** di Engine & Tentang.

| Perangkat | Remove BG foto | Remove BG video | Simpan video |
|---|---|---|---|
| Apple Silicon | CPU lewat ONNX (di Mac kami lebih cepat dari CoreML) | GPU lewat MPS | VideoToolbox atau x264 |
| NVIDIA | DirectML, atau CUDA di paket Full | PyTorch CUDA | NVENC |
| AMD | DirectML, turun ke CPU kalau gagal | PyTorch CPU | AMF |
| Intel | DirectML, turun ke CPU kalau gagal | PyTorch CPU | Quick Sync |
| CPU saja | ONNX CPU | PyTorch CPU | x264 |

Jalur GPU di Windows belum teruji di perangkat keras sungguhan. Di PC NVIDIA, paket Full versi CUDA jauh lebih besar karena wheel PyTorch CUDA membawa library CUDA sendiri (perkiraan ±7 GB, belum diukur). Paket Standard di Windows memilihkan PyTorch otomatis waktu kamu mengunduh Remove BG video: CUDA di PC NVIDIA, CPU di AMD dan Intel. Paket Full Windows membawa PyTorch CPU, dan di PC NVIDIA ada tombol opsional **Upgrade Video ke Akselerasi CUDA**.

</details>

<details>
<summary><b>Bisa dipakai buat jualan? Soal lisensi</b></summary>

<br>

Kode PutaranFile berlisensi MIT. Remove BG foto (BiRefNet, MIT) aman dipakai untuk apa pun. Remove BG video memakai MatAnyone dengan **S-Lab License 1.0, hanya untuk pemakaian non-komersial**. Paket Full membawa MatAnyone apa adanya, lengkap dengan `LICENSE`-nya. Paket Standard tidak membawanya; kamu mengunduhnya sendiri kalau memilih paket Video. Rinciannya ada di [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

</details>

<details>
<summary><b>Bisa di Mac Intel atau Windows ARM?</b></summary>

<br>

Belum. macOS butuh versi 14+ di Apple Silicon. Windows butuh versi 10 (1809+) atau 11 di x64.

</details>

## Bangun dari source

macOS cukup Command Line Tools, tanpa Xcode. Windows butuh .NET 8 SDK.

```sh
swift build -c release                 # biner macOS
swift test                             # tes unit (yang butuh model atau filee dilewati kalau gak ada)
scripts/make-dmg.sh                    # dist/PutaranFile-macOS-arm64.dmg (Standard, runtime ikut; unduh dan cek SHA256 dulu)
scripts/make-dmg.sh dist/x.dmg full    # + PyTorch dan MatAnyone; `none` = build kecil tanpa runtime
dotnet test windows/PutaranFile.Windows.sln -c Release   # tes Windows
```

Panduan lengkapnya, termasuk letak kode dan cara membuat rilis, ada di [CONTRIBUTING.md](CONTRIBUTING.md). Yang berubah di tiap versi ada di [CHANGELOG.md](CHANGELOG.md).

```
Package.swift  Sources/  Tests/       # app macOS (Swift Package: DonutCore + PutaranFile)
windows/                               # app Windows (.NET 8 + WPF): PutaranFile.Core, .Core.Tests, .App
tools/smart-rembg/                     # mesin Remove BG (Python); model dan Python datang dari paket atau Setup
scripts/                               # bundle.sh, bundle-runtime.sh, make-dmg.sh, make-manifest.py, install-quick-action.sh
windows/installer/                     # pemasang Setup.exe (Inno Setup)
windows/scripts/                       # bundle-runtime.ps1, uji pasang dan uji seret (e2e-*.ps1)
docs/                                  # PLAN, GLOSSARY, HANDOFF, WINDOWS-SYNC, images
```

Tiap push diuji oleh `.github/workflows/ci.yml`. Rilis dibuat otomatis waktu tag `v*.*.*` didorong (`release.yml`).

## Lisensi dan kredit

Berkas [`LICENSE`](LICENSE) (MIT) hanya mencakup kode PutaranFile. Komponen lain ikut di dalam paket rilis (folder `bundled`, dari sumber resminya, SHA-256 dipin) atau diunduh app waktu kamu menyiapkan engine video. Masing-masing tetap memakai lisensinya sendiri, dan yang paling perlu kamu perhatikan adalah MatAnyone: **Remove BG video hanya boleh dipakai non-komersial**.

| Komponen | Lisensi |
|---|---|
| Filee (konversi) | MIT |
| BiRefNet (Remove BG foto) | MIT |
| PyMatting (tepi bersih) | MIT |
| MatAnyone (Remove BG video) | S-Lab License 1.0, hanya non-komersial |
| FFmpeg (build statis, dipakai sebagai program terpisah) | GPL v3 sebagaimana dibangun (ada x264 dan kawan-kawan) |
| Python 3.12 (python-build-standalone) | PSF |

Rincian lengkapnya ada di [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

<details>
<summary><b>English summary</b></summary>

<br>

**PutaranFile**, *throw it into the ring, done.* A macOS menu-bar app and a Windows tray app (preview). Hold **⌥ (Mac) or Shift (Windows) and drag a file**, and a Liquid Glass ring appears at your cursor with context-aware actions: convert formats, compress (3 levels), merge PDFs, and offline AI background removal for photos and video with no white halo. Free, 100% local, 0% CPU when idle.

- **Download:** [latest release](https://github.com/xvierpalopo/putaranfile/releases/latest). **Standard** (`PutaranFile-macOS-arm64.dmg` for macOS 14+ on Apple Silicon, `PutaranFile-Windows-x64.zip` for Windows 10/11 x64, v0.3.0 Beta, [pinned to the v0.3.0 release](https://github.com/xvierpalopo/putaranfile/releases/tag/v0.3.0)): conversion, compression and photo background removal work out of the box, video is one click in the app. **Full** (`-Full`): video is inside too. Python, FFmpeg and `filee` are bundled, so nothing else needs installing. Neither build is signed: on macOS run `xattr -cr /Applications/PutaranFile.app` or use *Open Anyway*; on Windows check `SHA256SUMS.txt`, then *More info → Run anyway*.
- **v0.4.0:** a six-page Control Center window, a silent *Launch at Login* (menu bar or tray only), remappable drag key, mouse button, Hold-to-Open and global shortcut, three engine packs with a two-step delete confirmation, and seven video size presets (macOS-only release for now; Windows stays on v0.3.0 Beta until the sync lands, see [`docs/WINDOWS-SYNC.md`](docs/WINDOWS-SYNC.md)).
- **Licences:** MIT for this code. Video background removal uses MatAnyone (S-Lab License 1.0), non-commercial only. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

</details>

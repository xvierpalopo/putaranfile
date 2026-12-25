# HANDOFF: 0.4.1, Windows menyusul dengan pemasang

Tanggal: 2026-12-26 · Repo: https://github.com/xvierpalopo/putaranfile. Riwayat milestone sebelumnya ada di git dan [PLAN.md](PLAN.md).

## 1. Keadaan sekarang

| | macOS | Windows |
|---|---|---|
| Rilis publik terakhir | v0.4.1 | v0.4.1 |
| Isinya | v0.4.0 + perbaikan Remove BG video di "CPU saja" (bagian 3) | redesign, `Setup.exe`, dan perbaikan di bawah |
| Unduhan | `.dmg` Standard dan Full | `Setup.exe` dan `.zip`, masing-masing Standard dan Full |

v0.4.1 terbit 2026-12-26 setelah dua putaran penuh, masing-masing 14 job lolos: [putaran 1](https://github.com/xvierpalopo/putaranfile/actions/runs/51822771692) (uji saja) dan [putaran 2](https://github.com/xvierpalopo/putaranfile/actions/runs/51833989449) (dari tag, lalu menerbitkan). Catatan rilisnya ditulis tangan; `release.yml` hanya menulis catatan otomatis berisi ukuran file, jadi ganti dengan `gh release edit <tag> --notes-file ...` setelah terbit.

Tag rilis hanya dibuat setelah pemilik repo bilang ya. Kalau job macOS dibatalkan tanpa langkah apa pun, GitHub sedang kekurangan mesin Mac: `gh run rerun <id> --failed` mengulang job itu saja.

## 2. Yang berubah di Windows

- **Pemasang** (`windows/installer/PutaranFile.iss`, Inno Setup 6.7): per pengguna, tanpa hak admin, bahasa Indonesia dan Inggris. Memperbarui di atas salinan yang sedang berjalan, dan membuang runtime lama supaya dua versi tidak tercampur. Uninstall bertanya soal data; uninstall senyap selalu menyimpannya. `AppId` tidak boleh diganti.
- **Remove BG hanya muncul kalau mesinnya ada** (`EnginePack.cs`). Sebelumnya paket Standard menawarkannya untuk video, lalu gagal.
- **Seret dulu, baru tahan Shift.** Kalau Shift ditahan duluan, Explorer memilih serentang file (terukur: 4 item ikut terseret, bukan 1). Teks di app dan README sudah dibalik urutannya.
- **Melepas file di lubang Donut = batal.** Dulu lubangnya tembus ke Explorer di bawahnya.
- **Pencegahan, belum pernah terlihat gagal di uji:** Donut menunggu drop mendarat sebelum menutup, drop selalu dilaporkan sebagai salinan, dan hook mouse punya thread sendiri supaya Windows tidak melepasnya saat UI sibuk.
- `--quit`, `--doctor <file> [--full]`, dan catatan error di `%LOCALAPPDATA%\PutaranFile\logs\error.log`.

## 3. Yang berubah di macOS

- **Remove BG video di "CPU saja" gagal sejak v0.4.0** (`Expected all tensors to be on the same device, mps:0 and cpu`). MatAnyone memilih GPU sendiri waktu di-import, dan tidak ada variabel lingkungan yang bisa menyembunyikan GPU Mac. Sekarang `tools/smart-rembg/smart_rembg/video.py` membuat `torch.backends.mps.is_available` menjawab `False` sebelum MatAnyone di-import. Urutannya penting: menambalnya sesudah import tidak mempan.
- `tools/smart-rembg/` biasanya tidak boleh disentuh. Pemilik repo mengizinkan perubahan ini saja, khusus file itu.

## 4. Bagaimana ini diuji

| Uji | Di mana |
|---|---|
| Tes unit macOS, Windows, dan lapisan Python | `ci.yml`, tiap push |
| Seret sungguhan dari jendela Explorer ke Donut | `windows/scripts/e2e-ui.ps1`, tiap push |
| Pasang → pakai → perbarui saat berjalan → pakai lagi → hapus | `windows/scripts/e2e-setup.ps1`, `release.yml` |
| Paket tanpa prasyarat (PATH hanya System32 / `/usr/bin`), termasuk Remove BG video sungguhan di paket Full | `release.yml`, `.zip` dan `.dmg` |
| Semua layar, terang dan gelap | artefak `windows-screens` dan `macos-screens` |

Jalankan `release.yml` lewat **Run workflow** untuk membangun dan menguji semua paket tanpa menerbitkan apa pun.

## 5. Belum terbukti

- **GPU di Windows** (CUDA, DirectML, NVENC, AMF, Quick Sync): mesin CI tidak punya GPU.
- **Windows 10 dan 11 edisi rumahan**: CI memakai Windows Server 2025, yang shell-nya sama dengan Windows 11.
- **Layar DPI tinggi dan banyak monitor**: CI hanya satu layar 1024x768 pada 100%.
- **SmartScreen**: build belum ditandatangani, jadi peringatannya tetap muncul. Hanya sertifikat code signing yang menghilangkannya.
- Gatekeeper di Mac lain, dan klik nyata "Remove BG Pro" di Finder.

## 6. Langkah berikut

1. Uji manual di PC Windows 10/11 sungguhan, terutama yang punya GPU.
2. Port sisa fitur v0.4.0 ke Windows: lihat [WINDOWS-SYNC.md](WINDOWS-SYNC.md).

# Ikut mengembangkan PutaranFile

Laporan bug, usul fitur, dan pull request semuanya diterima. Bahasa Indonesia atau Inggris sama-sama boleh. *(English is welcome too.)*

## Melaporkan bug

Pakai [formulir issue](https://github.com/xvierpalopo/putaranfile/issues/new/choose). Yang paling membantu: versi aplikasi, jenis file, dan langkah untuk mengulanginya.

## Menyiapkan proyek

| | macOS | Windows |
|---|---|---|
| Butuh | macOS 14+, Apple Silicon, Command Line Tools (Swift 6) | Windows 10/11 x64, .NET 8 SDK |
| Bangun | `swift build -c release` | `dotnet build windows/PutaranFile.Windows.sln -c Release` |
| Tes | `swift test` | `dotnet test windows/PutaranFile.Windows.sln -c Release` |
| Jalankan | `scripts/bundle.sh`, lalu buka `dist/PutaranFile.app` | `dotnet run --project windows/PutaranFile.App` |

Tes yang butuh FFmpeg, `filee`, atau model AI akan melewati dirinya sendiri kalau alat itu tidak ada.

## Letak kode

| Folder | Isi |
|---|---|
| `Sources/DonutCore` | Logika macOS tanpa UI: katalog format, antrean kerja, setup engine |
| `Sources/PutaranFile` | Aplikasi macOS (SwiftUI, AppKit, Metal) |
| `windows/PutaranFile.Core` | Logika yang sama untuk Windows (C#) |
| `windows/PutaranFile.App` | Aplikasi Windows (WPF) |
| `windows/installer` | Pemasang `Setup.exe` (Inno Setup) |
| `tools/smart-rembg` | Mesin Remove BG (Python) |
| `docs` | Rencana, istilah, dan catatan serah terima |

`DonutCore` dan `PutaranFile.Core` sengaja memakai nama dan aturan yang sama. Kalau mengubah perilaku di satu sisi, ubah juga sisi lainnya, atau tulis di PR kenapa tidak.

## Aturan yang dijaga

- File asli pengguna tidak pernah ditimpa atau dihapus.
- Saat diam, aplikasi tidak menjalankan apa pun: tanpa timer, tanpa proses latar.
- Tidak ada irisan yang pasti gagal. Kalau alatnya belum ada, irisannya tidak muncul.
- Tidak ada file yang dikirim ke internet.

## Pull request

Buat cabang dari `main`, satu topik per PR. CI menjalankan semua tes, termasuk menyeret file sungguhan di Explorer (`windows/scripts/e2e-ui.ps1`). Kontribusimu dirilis dengan [lisensi MIT](LICENSE).

## Membuat rilis (pengelola)

1. Perbarui `CHANGELOG.md` dan `windows/Directory.Build.props`.
2. Jalankan workflow **release** secara manual di `main`: semua paket dibangun dan diuji tanpa menerbitkan apa pun.
3. Kalau hijau, dorong tag `vX.Y.Z`. Workflow yang sama menerbitkan rilisnya.

# Keamanan

## Melaporkan celah

Jangan buka issue publik untuk celah keamanan. Laporkan lewat [Security → Report a vulnerability](https://github.com/xvierpalopo/putaranfile/security/advisories/new). Laporannya hanya terlihat oleh pengelola.

*Please report vulnerabilities privately through the link above, not in a public issue.*

## Versi yang didukung

Hanya [rilis terbaru](https://github.com/xvierpalopo/putaranfile/releases/latest) yang mendapat perbaikan.

## Yang perlu diketahui

- Aplikasi belum ditandatangani. Cocokkan SHA-256 unduhanmu dengan `SHA256SUMS.txt` di halaman rilis yang sama, dan unduh hanya dari repo ini.
- Semua pemrosesan terjadi di komputermu. Aplikasi hanya membuka koneksi saat kamu meminta mengunduh engine, dan `filee` serta model AI dicek SHA-256-nya.

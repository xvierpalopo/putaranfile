# Riwayat perubahan

Semua perubahan yang terasa oleh pengguna. Unduhan tiap versi ada di [halaman rilis](https://github.com/xvierpalopo/putaranfile/releases).

## 0.4.1 (2026-12-26)

Windows menyusul ke seri 0.4, sekarang dengan pemasang.

### Windows

- **Baru: `Setup.exe`.** Satu unduhan, klik dua kali, selesai. Tanpa hak admin, masuk Start menu, dan bisa dihapus dari Pengaturan Windows. Versi `.zip` tetap ada sebagai versi portabel.
- **Baru:** Control Center enam tab, logo dan warna ungu, pengaturan gestur, pintasan global, ukuran dan kejernihan Donut, mulai saat login tanpa jendela.
- Tombol bawaan untuk membuka Donut sekarang `Shift`, bukan `Ctrl`, karena `Ctrl` + seret di Explorer berarti salin.
- Remove BG hanya muncul kalau mesinnya sudah terpasang. Sebelumnya paket Standard menawarkan Remove BG untuk video, lalu gagal.
- Jendela aplikasi selalu muat di layar. Sebelumnya, di laptop dengan skala 150%, bar judulnya bisa keluar layar.
- Melepas file di tengah lingkaran sekarang selalu berarti batal. Sebelumnya file bisa jatuh ke folder di bawahnya.
- Donut tetap responsif saat komputer sibuk memproses AI.
- Menu klik kanan otomatis mengikuti kalau aplikasi dipindah ke folder lain.
- Kalau ada error, catatannya tersimpan di `%LOCALAPPDATA%\PutaranFile\logs\error.log` dan aplikasi tetap jalan.

### macOS

- Remove BG video jalan lagi saat perangkat disetel ke **CPU saja**. Sebelumnya langsung gagal, karena mesin AI-nya tetap memakai GPU Mac.
- Selain itu sama dengan 0.4.0.

## 0.4.0 (2026-12-05), khusus macOS

- Control Center enam tab: Beranda, Umum, Pintasan & Gestur, Lingkaran Donut, Tampilan, Engine & Tentang.
- Tujuh pilihan ukuran video, dari Asli sampai 144p.
- Tiga paket engine. Pindah ke paket yang lebih kecil bertanya dua kali sebelum menghapus file AI.
- Remove BG hanya muncul kalau paket dan mesinnya mendukung.
- Mulai saat login tanpa jendela, dan aplikasi hanya terbuka satu salinan.
- Perbaikan klik yang tidak merespons di Control Center.

## 0.3.0 (2026-12-04)

- Python, FFmpeg, `filee`, dan model AI ikut di dalam paket. Tidak perlu lagi Homebrew, `winget`, atau Python.
- Dua paket per sistem: Standard dan Full (termasuk Remove BG video).
- Salinan ganda dari versi lama ditawarkan untuk dibersihkan.

## 0.2.0 (2026-12-04)

- Rilis Windows pertama (Preview).
- Quick Setup dengan tiga profil penyimpanan, dan deteksi GPU otomatis (NVIDIA, AMD, Intel).

## 0.1.0 (2026-12-04)

- Rilis publik pertama untuk macOS Apple Silicon: Donut di kursor, Remove BG foto dan video, kompres, konversi, Merge PDF, ZIP, dan Quick Action Finder.

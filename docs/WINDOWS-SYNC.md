# WINDOWS-SYNC: apa yang berubah di macOS (v0.4.0) dan harus ikut ke Windows

Dokumen ini untuk sesi Claude di laptop Windows. Tujuannya: memindahkan perubahan macOS di bawah **1:1** ke `windows/` (C# .NET 8 + WPF), tanpa menebak. Semua aturan di sini sudah diuji di macOS; angka-angka di §2.4 dan §4 bisa langsung jadi test xUnit.

Aturan main (dari pemilik repo): jangan buat tag rilis sebelum mereka mengecek; commit tanpa `Co-Authored-By` atau baris atribusi apa pun; `git fetch` dan bandingkan `origin/main` sebelum push; jangan amend commit yang sudah di-push; jangan menyentuh `tools/smart-rembg/`.

Sumber kebenaran logika ada di `Sources/DonutCore/` (Swift, murni, tanpa AppKit). Nama file Swift disebut di tiap bagian supaya bisa dibaca berdampingan dengan C#.

---

## 1. Status: macOS vs Windows

> Diperbarui 2026-12-25 (0.4.1): Windows punya pemasang `Setup.exe`, dan Remove BG per paket sudah di-port. Yang belum: ukuran video (§2.4), turun paket dua tahap (§2.3), posisi jendela yang tersimpan antar sesi (§2.1.4; jendelanya sudah selalu muat di layar), baris Status engine (§2.5), dan banner setup (§3.2).

| Area | macOS (working tree, belum di-commit saat dokumen ini ditulis) | Windows (`3a2b2a8`, v0.4.0) | Yang harus dikerjakan |
|---|---|---|---|
| Versi | semua ini masih **v0.4.0** (label kerja di komentar kode sudah disamakan), **belum ada tag** | `Directory.Build.props` = 0.4.0 | tidak ada kenaikan versi; tag hanya bila pemilik repo bilang |
| `--background` / login: tanpa jendela | ada (`LaunchMode.plan`) | ada (`LaunchMode.IsBackground`, `Program.cs`) | cek checklist §5.1 |
| Buka lagi saat sudah jalan → jendela ke depan | ada (`LaunchMode.reopen`, `applicationShouldHandleReopen`) | `SingleInstance` (mutex + named pipe, `--show`) sudah ada | pastikan jendela di-restore (minimized), fokus, tanpa proses kedua |
| Tutup jendela: sembunyi / keluar | ada (`LaunchMode.close`) | `CloseWindowToTray` sudah ada | cek: tombol Taskbar hilang saat sembunyi, CPU 0% |
| Banner setup ringkas (tidak memblokir) | **baru** (`SetupBanner`) | panel setup penuh | §3.2 |
| Posisi/ukuran jendela tersimpan + clamp ke layar | **baru** (`WindowPlacement.safeFrame`) | belum ada | §2.1.4 |
| Tab awal selalu Beranda | **baru** | belum | §2.1.5 |
| Radio "Paket engine" + tombol "Siapkan Engine" ungu | **baru** | radio masih warna sistem (cek) | §3.1 |
| Remove BG per paket (Donut + chip Beranda) | **baru** (`RemoveBGAccess`) | **selesai di 0.4.1** (`EnginePack.cs`, `EnginePackTests.cs`) | sisa: label "di luar paket ini" di editor Donut |
| Turun paket: konfirmasi 2 tahap | **baru** (`PackChange`) | belum (ganti paket langsung) | §2.3 |
| Ukuran video (7 preset) | **baru** (`VideoResolution`) | belum | §2.4 |
| Teks lingkup ukuran video di UI | **baru** | belum | §3.3 |

Yang **tidak** berubah dan tidak perlu disentuh: gesture/Donut/lapisan kaca, tema, katalog format, Remove BG engine, `smart-rembg`.

---

## 2. Kontrak per perubahan

### 2.1 Siklus hidup (Lifecycle.swift)

Fungsi murni, satu per keputusan. Di C# taruh di `PutaranFile.Core` (mis. `Lifecycle.cs`) supaya bisa diuji tanpa WPF.

#### 2.1.1 Peluncuran

```
quiet       = isBackground(args, loginItem) || filesAtLaunch || selfTest
showsWindow = openWindowOnManualLaunch && !quiet
```

- `quiet` = hanya ikon tray, tanpa jendela, tanpa ikon taskbar. Login item, `--background`, start dengan file (menu konteks Explorer), dan self-test semuanya `quiet`.
- Peluncuran manual (Start menu, pintasan, klik dua kali): jendela Control Center terbuka dan fokus, kecuali pengaturan "Buka jendela ini saat aplikasi dibuka manual" mati.
- Saat idle (tanpa jendela, tanpa job) proses harus 0,0% CPU.

#### 2.1.2 Buka lagi saat sudah berjalan

```
reopen(windowOpen, minimized) =
  !windowOpen -> createAndShow          // jendela disembunyikan ke tray: dibuat/ditampilkan lagi, di Beranda
  minimized   -> deminiaturizeAndFocus  // restore + fokus
  else        -> focus                  // sudah terbuka (mungkin di belakang aplikasi lain): ke depan + keyboard
```

Tidak pernah proses kedua. Di Windows jalurnya: proses kedua gagal memegang mutex → kirim `--show` lewat pipe → proses pertama menjalankan `reopen`. Peluncuran kedua yang `--background` (login item ganda) langsung keluar tanpa mengirim apa pun.

#### 2.1.3 Tombol tutup (X / Alt+F4)

```
close(settings) = closeWindowToTray ? hideToTray : quit
```

- `hideToTray`: jendela disembunyikan, ikon taskbar hilang (kecuali "Tampilkan di Dock/taskbar" aktif), proses, Donut, dan ikon tray tetap berjalan, CPU 0%.
- `quit`: keluar bersih; semua proses anak dihentikan (di Windows: Job Object sudah melakukannya).
- Key JSON: `closeWindowToTray` (default `true`). Sudah ada di `Settings.cs`.

#### 2.1.4 Posisi jendela (WindowPlacement.safeFrame)

Konstanta: `defaultSize` 1020×660, `minSize` 940×600, pegangan title bar 120×28.

```
safeFrame(saved?, screens[]):   // screens = area kerja tiap monitor (tanpa taskbar), yang utama pertama
  main = screens.first(non-empty); tanpa monitor -> origin 0,0 ukuran default
  saved nil / tidak finite / ukuran <= 0           -> centred(defaultSize) di main
  title = strip atas jendela setinggi 28
  reachable(s) = title ∩ s lebarnya >= min(120, lebar jendela) && tingginya >= 28 * 0.75
  tak ada monitor yang reachable                    -> centred(saved.size) di main     // monitor sudah dicabut
  selain itu: screen = reachable dengan irisan terluas;
    w = clamp(saved.w, min(minW, screen.w) ... screen.w); h serupa;
    x = clamp(saved.x, screen.minX ... screen.maxX - w); y serupa
centred(s) = ukuran di-clamp ke [min(minSize, main) ... main], titik tengah = tengah main
```

Hasil selalu berada penuh di dalam satu monitor. Dipanggil **setiap kali jendela ditampilkan**, bukan hanya saat start. Di Windows: simpan `Left/Top/Width/Height` (dan state Normal) di `settings.json` atau file kecil, hormati DPI, dan pakai `SystemParameters.WorkArea`/`Screen.AllScreens` untuk `screens`. Perhatikan sumbu Y: di WPF Y ke bawah, jadi "strip atas" = `[top, top + 28]`.

Test macOS: `LifecycleTests.swift` (suite `WindowPlacementTests`). Port kasus-kasusnya: monitor tersimpan sudah dicabut, jendela lebih besar dari layar, title bar di luar layar, layar kedua di kiri (koordinat negatif).

#### 2.1.5 Tab awal

Jendela yang kembali dari tray **selalu** dibuka di Beranda. Jendela yang sudah terbuka dan hanya dibawa ke depan tetap di halaman terakhir. Di macOS: `AppModel.homeReset` naik satu tiap `show()` dari keadaan tersembunyi; `ControlCenterView` mendengarnya dan memilih Beranda.

### 2.2 Paket engine dan Remove BG (EnginePack.swift, Donut.swift)

Tiga paket `StorageProfile`: `Core` "Konversi saja" (rank 0), `Photo` "+ Remove BG Foto" (1), `Full` "+ Foto & Video" (2). Nilai `Rank` belum ada di C#: tambahkan (`Core=0, Photo=1, Full=2`).

Remove BG ditawarkan hanya bila **paket mengizinkan DAN mesinnya benar-benar terpasang**:

| Paket | Foto | Video |
|---|---|---|
| Konversi saja | tidak | tidak |
| + Remove BG Foto | ya | tidak |
| + Foto & Video | ya | ya |

```
RemoveBGAccess { photo, video }
tier(p)                 = { photo: p.rank >= 1, video: p.rank >= 2 }
resolve(p, installed)   = { photo: tier.photo && installed.photo, video: tier.video && installed.video }
InstalledEngines        = Setup.installedEngines(env):
  photo = engineState(.photo).ok && modelsState(.photo).ok     // paket Python + BiRefNet
  video = engineState(.full).ok  && modelsState(.full).ok      // + PyTorch, sumber MatAnyone, bobotnya
allows(media)           = media == photo ? photo : video
```

Aturan penting:
- Paket **lebih kecil** menyembunyikan apa yang tidak dimuatnya walau file-nya masih ada di disk (file disimpan untuk jalan balik). Paket **lebih besar** yang mesinnya belum terpasang juga menyembunyikannya: Slice tidak boleh berujung "mesin belum terpasang".
- `SlicePlanner.Slices(side, files, settings, access)` dan `RawSlices` mendapat parameter `access`. `null` = apa yang diizinkan paket saja (`tier(settings.Profile)`, semua mesin dianggap terpasang). Pin Remove BG pada urutan Slice juga difilter `access.allows`.
- Slice lain tidak bergeser urutannya ketika Remove BG hilang (`theSliceFollowsThePackWithoutMovingTheOthers`).
- **Donut asli**: `access = AppModel.Access` (= `resolve(Profile, Installed)`), dihitung ulang tiap Donut dibuka.
- **Chip aksi di Beranda dan popover**: sama, pakai `access`.
- **Editor Donut (halaman "Lingkaran Donut")**: tetap menampilkan **semua** Slice (`access: all`). Baris Remove BG yang tidak tersedia diberi label oranye kecil: `di luar paket ini` bila `Profile.rank` di bawah syarat, selain itu `belum terpasang`; tooltip = `whyNot`.
- **"Uji Donut" (mode test)**: `access = all` agar simulasi penuh; Slice Remove BG yang sebenarnya tidak tersedia memakai detail `Simulasi: paketmu belum memuat ini`; judul ringkasan `Uji Donut · simulasi lengkap` bila paket nyata tidak memuat semuanya, selain itu `Uji Donut`.
- **Jalur non-Donut** (menu konteks Explorer "Remove BG Pro", Pilih File…, seret ke jendela): `AppModel.Add` menyaring file yang tak diizinkan, tidak memulai job yang pasti gagal, dan mengisi `notice` dengan alasan. Bila ada yang ditolak, jendela Control Center ditampilkan supaya alasannya terbaca (di macOS: Quick Action Finder diam-diam, jadi jendela yang bicara).
- `whyNot(media, tier, installed)` mengembalikan kalimat (persis ini):
  - tier kurang: `Remove BG <Foto|Video> butuh paket “<judul paket syarat>”. Ganti di Engine & Tentang.`
  - mesin belum ada: `AI Hapus Latar <Foto|Video> belum terpasang. Tekan Siapkan Engine di Beranda.`
  - lainnya `null`.
- `AppModel.Installed` dihitung saat start dan di-refresh setiap status setup berubah (instal selesai/dibatalkan, penghapusan) dan setiap perubahan paket.

### 2.3 Turun paket dengan konfirmasi 2 tahap (PackChange)

**Tidak pernah** menghapus model AI / PyTorch diam-diam. State machine murni (Core), efek dijalankan pemanggil.

```
type Disk      { video: long, photo: long }            // byte nyata di disk
type Component { kind: Video|Photo, title, bytes }
type Plan      { from, to, components[] , bytes = sum, includesPhoto }
type Step      = KeepOrDelete(plan) | ConfirmDelete(plan)     // tahap 1 | tahap 2
type Event     = Keep | AskDelete | ConfirmDelete | Cancel
type Start     = Apply(profile) | Ask(step)
type Effect    = Apply(profile) | DeleteThenApply(plan, profile) | Abort

start(current, target, disk):
  target.rank >= current.rank                      -> Apply(target)     // naik / sama: tak pernah bertanya
  parts = []
  target.rank < Full  && disk.video > 0 -> parts += Component(Video, "AI Hapus Latar Video (MatAnyone · PyTorch)", disk.video)
  target.rank < Photo && disk.photo > 0 -> parts += Component(Photo, "AI Hapus Latar Foto (BiRefNet)", disk.photo)
  parts.isEmpty ? Apply(target) : Ask(KeepOrDelete(Plan(current, target, parts)))

reduce(step, event) -> (next?, effect?):
  (KeepOrDelete p, Keep)           -> (null,            Apply(p.to))             // file disimpan
  (KeepOrDelete p, AskDelete)      -> (ConfirmDelete p, null)
  (ConfirmDelete p, ConfirmDelete) -> (null,            DeleteThenApply(p, p.to))
  (_, Cancel)                      -> (null,            Abort)                   // dari tahap mana pun: paket TIDAK berubah, tak ada yang dihapus
  (anything else)                  -> (step, null)                               // event yang bukan milik tahap itu diabaikan
```

Tabel hasil (diuji di `EnginePackTests.swift`, suite `PackChangeTests`):

| Skenario | Hasil |
|---|---|
| Simpan di tahap 1 | `Apply(target)`, tidak ada file dihapus |
| Batal di tahap 1 | `Abort`, paket tetap |
| Tahap 1 → "Hapus…" → Batal di tahap 2 | `Abort`, paket tetap, tidak ada yang dihapus |
| Tahap 1 → "Hapus…" → "Ya, Hapus Permanen" | `DeleteThenApply`: hapus dulu; **hanya bila berhasil** paket diganti |
| `ConfirmDelete` saat masih di tahap 1 | diabaikan (tidak menghapus) |

Efek penghapusan (`PackChange.delete(plan)`), hanya di dalam folder runtime, lewat `GuardedRemove` yang sudah ada di `Setup.cs`:
- `plan.includesPhoto` → `Storage.RemoveAi()` (venv, model, vendor, cache numba, dan situs video: semua AI).
- selain itu → `Storage.RemoveVideo()` (PyTorch + MatAnyone saja; foto tetap jalan).
- Gagal (mis. checkout tertaut/symlink yang ditolak guard): lempar error, **paket tidak diubah**, pesan: `Gagal menghapus, paket tidak diubah: <error>`.
- Setelah selesai (sukses atau gagal): refresh status setup, `Installed`, ruang kosong, `Storage.Usage`, dan daftar duplikat, **seketika** (tab Engine & Tentang tidak boleh menunjukkan angka lama).

Pengukuran untuk dialog (`Storage.packDisk`): hanya `video` (PyTorch + MatAnyone) dan `photo` (model BiRefNet + venv tanpa bagian torch). **Jangan** menelusuri paket aplikasi atau folder `filee` (itu `Storage.Usage` yang lambat). Jalankan di luar UI thread; selama itu tampilkan `Memeriksa file AI di disk…` dan nonaktifkan radio. Hasilnya harus sama dengan angka `Storage.Usage` untuk runtime yang sama (ada tes untuk itu).

Alur UI dan teks persis (sama untuk jendela utama dan popover/tray; lapisan gelap menutup seluruh jendela dan menelan klik; Esc = Batal). **Semua kalimat ada di `DeleteCopy` (EnginePack.swift): salin apa adanya ke satu kelas statis C# (`DeleteCopy.cs`) dan jangan menulis ulang di XAML/code-behind.** `size` = format ukuran di bawah; contoh di sini memakai `1,17 GB`.

Tahap 1: judul `Pindah ke “<judul paket baru>”?`, subjudul `File AI di bawah tidak dipakai paket ini, tapi masih ada di disk. Tidak ada yang dihapus kecuali kamu minta.` Daftar komponen: ikon (film untuk video, foto untuk foto), nama komponen, ukuran `±<ukuran>`. Tiga tombol, dari atas:
1. **Pindah Paket, Simpan File AI** (utama, ungu, default/Enter). Catatan di bawahnya: `Pilihan Hapus Latar di Donut menyesuaikan paket baru. File tetap ada, jadi pindah balik tidak perlu unduh ulang.`
2. **Hapus File AI untuk Hemat Ruang…** (sekunder, netral).
3. **Batal** (teks polos).

Tahap 2 (ikon tempat sampah merah): judul `Hapus ±1,17 GB file AI?` (total semua komponen), subjudul `Dihapus permanen dan tidak bisa dibatalkan.` Daftar komponen yang sama dengan ukuran nyata. Teks: `File langsung dihapus dari disk (tidak lewat Tempat Sampah). <fitur> tidak bisa dipakai lagi sampai diunduh ulang (±1,17 GB, butuh internet).` dengan `<fitur>` = `Hapus Latar Foto dan Video` bila ada komponen foto **dan** video, `Hapus Latar Foto` bila foto saja, `Hapus Latar Video` bila video saja (`Plan.featureName`). Di Windows ganti "Tempat Sampah" jadi "Recycle Bin". Tombol: **Ya, Hapus Permanen** (merah tua `#C72626`, teks putih; selama menghapus: `Menghapus…` dan nonaktif) dan **Batal**.

Catatan hasil di bawah radio paket: simpan: `Pindah ke “<paket>”. File AI (±1,17 GB) tetap ada; bisa balik tanpa unduh ulang.`; hapus: `Pindah ke “<paket>”. File AI dihapus, ±2,27 GB dibebaskan.`; gagal: `Gagal menghapus, paket tidak diubah: <error>`.

Tombol hapus di kartu **Penyimpanan** memakai konfirmasi yang sama kerasnya (dialog sistem, tombol utama `Hapus Permanen` + `Batal`):
- `Hapus AI Video` → judul `Hapus AI Video?`, isi `AI Hapus Latar Video (±1,17 GB) dihapus permanen. Hapus Latar Video tidak bisa dipakai lagi sampai diunduh ulang lewat Siapkan Engine (butuh internet). Hapus Latar Foto tetap jalan.` Hasil: `AI Video dihapus.`
- `Hapus Semua AI` → judul `Hapus semua file AI?`, isi `AI Hapus Latar Foto dan Video (±2,27 GB) dihapus permanen. Hapus Latar tidak bisa dipakai lagi sampai diunduh ulang lewat Siapkan Engine (butuh internet). Konversi dan kompres tetap jalan.` Hasil: `Semua file AI dihapus.`
- `Bersihkan Salinan Ganda` → judul `Bersihkan salinan ganda?`, isi `Menghapus ±<ukuran> salinan lama (<nama, dipisah koma>). App memakai file yang sama di dalam app, jadi tidak ada fitur yang hilang.` Tombol `Bersihkan`.

Format ukuran: `gb(bytes)` di macOS = `ByteCountFormatter` gaya `.file`: satuan desimal (1 GB = 10^9 byte), satuan menyesuaikan besar (KB, MB, GB) dan pemisah desimal mengikuti locale (`1,17 GB`, `143 MB`). Di dialog selalu diawali `±`. Pakai fungsi format ukuran yang sudah ada di Windows supaya konsisten dengan baris lain; yang penting angkanya byte nyata dari disk, bukan perkiraan.

### 2.4 Ukuran video (VideoResolution.swift, Compress.swift)

#### Pengaturan

| | |
|---|---|
| Nama properti | `AppSettings.VideoResolution` |
| Key JSON `settings.json` (camelCase) | `videoResolution` |
| Key UserDefaults macOS | `videoResolution` |
| Default | `asli` |
| Nilai wire | `asli`, `1080p`, `720p`, `480p`, `360p`, `240p`, `144p` |

**Perangkap C#:** nama enum tidak boleh diawali angka dan `JsonStringEnumConverter(CamelCase)` akan menulis `P1080` sebagai `"p1080"`. Buat `VideoResolutionConverter : JsonConverter<VideoResolution>` yang menulis/membaca string wire di atas dan memetakan nilai tak dikenal atau hilang ke `Asli` (jangan lempar; `settings.json` rusak tidak boleh menghentikan aplikasi). Daftarkan **sebelum** converter enum lain di `Opts.Converters`. Enum: `Asli, P1080, P720, P480, P360, P240, P144`. File lama tanpa key ini harus terbaca sebagai `Asli`.

Teks UI: `Asli` → judul `Asli (Tanpa ubah)`, judul pendek `Asli`; lainnya judul = nilai wire (`720p`).

Petunjuk per preset: 
- `asli`: `Ukuran video tidak diubah.`
- `1080p`, `720p`: `Rapi di layar besar. Ukuran file turun bila videonya lebih besar dari ini.`
- `480p`, `360p`: `Ringan untuk dikirim lewat chat. Video yang sudah lebih kecil tetap seperti aslinya.`
- `240p`, `144p`: `Sangat kecil, gambar kasar. Suara ikut dihemat (<96k|64k>) supaya filenya benar-benar ringan.`

#### Aturan skala (satu rumus untuk semua kontainer)

Angka preset = **sisi pendek** (jadi video vertikal 1080×1920 di 720p menjadi 720×1280, bukan 405×720).

1. Rasio aspek dijaga; kedua sisi diskalakan dengan `target / sisiPendek`.
2. **Tidak pernah memperbesar**: bila sisi pendek sudah ≤ target, ukuran dipertahankan (sisi ganjil dipotong 1 piksel ke bawah, tidak pernah dibesarkan).
3. Kedua sisi **selalu genap** (H.264/HEVC/VP9 dengan chroma 4:2:0 menolak ukuran ganjil). Saat mengecilkan dipakai bilangan genap terdekat.
4. `asli`: tidak ada filter sama sekali.

Filter ffmpeg (`scaleFilter`), ditulis persis, dengan `T` = target:

```
scale=w='<S(iw)>':h='<S(ih)>':flags=lanczos,setsar=1
S(v) = max(2,if(lte(min(iw,ih),T),trunc(v/2)*2,round(v*T/min(iw,ih)/2)*2))
```

Contoh 720p: `scale=w='max(2,if(lte(min(iw,ih),720),trunc(iw/2)*2,round(iw*720/min(iw,ih)/2)*2))':h='max(2,if(lte(min(iw,ih),720),trunc(ih/2)*2,round(ih*720/min(iw,ih)/2)*2))':flags=lanczos,setsar=1`

Kutip tunggal dan koma **bagian dari sintaks filter**. Di C# berikan lewat `ProcessStartInfo.ArgumentList` (satu elemen untuk nilai `-vf`), jangan digabung ke string `Arguments`, supaya tidak ada kutip ganda yang menggeser makna.

Padanan integer (dipakai UI untuk contoh ukuran dan tes), `s = min(w,h)`, `t = target`:

```
fit(d) = max(2, s <= t ? (d/2)*2 : ((d*t + s) / (2*s)) * 2)     // pembagian integer, d = w atau h
outputSize(w,h) = (fit(w), fit(h))        // w<=0 atau h<=0 atau asli -> (w,h) apa adanya
```

Sudah dibandingkan dengan ffmpeg sungguhan pada 90 kombinasi: 0 selisih. Tabel di §4.

#### Argumen ffmpeg per kontainer (`videoArguments(size, container, level)`)

Dasar: `-map 0:v:0 -map 0:a?`, lalu `-vf <scaleFilter>` bila ada.

| Kontainer | Video |
|---|---|
| `mp4`, `mov`, `mkv` | `-c:v libx264 -crf <videoCRF> -preset fast -pix_fmt yuv420p` |
| `webm` | `-c:v libvpx-vp9 -crf <vp9CRF> -b:v 0 -row-mt 1 -deadline good -cpu-used 4 -pix_fmt yuv420p` |

`videoCRF` (sudah ada): Ringan 20, Seimbang 26, Kuat 32. **Baru** `vp9CRF`: Ringan 28, Seimbang 33, Kuat 38.

Audio:
- ukuran `240p`: `-c:a aac -b:a 96k -ac 2` (webm: `libopus`, bitrate sama).
- ukuran `144p`: `-c:a aac -b:a 64k -ac 2` (webm: `libopus`).
- selain itu: webm → `-c:a libopus -b:a 128k`; lainnya → `-c:a copy`.

`-movflags +faststart` hanya untuk `mp4` dan `mov` (kontainer lain tidak mengenalnya).

Argumen tetap di depan (sudah ada): `-hide_banner -nostdin -nostats -y -progress pipe:2 -i <input>`.

#### Cakupan dan routing engine

Berlaku untuk: **Kompres video** (hasil MP4 H.264) dan **konversi video ke MP4, MOV, MKV, WebM**. Tidak berlaku untuk GIF, audio (MP3/M4A), foto, dan **Remove BG Video** (ukurannya tetap asli; ini harus tertulis di UI, §3.3).

```
Compress.sizedTargets = {mp4, mov, mkv, webm}
Compress.resizes(job) = job.resolution != asli && kelas(job.input) == video &&
                        (action == compress || (action == convert(f) && f in sizedTargets))
Job.engine: convert(f) -> (f in ffmpegOnly || resizes(job)) ? ffmpeg : filee      // filee tidak punya opsi ukuran
```

Jadi `Asli` tetap lewat `filee` (perilaku lama, byte-identik), dan hanya yang diubah ukurannya pindah ke ffmpeg. Job punya field baru `Resolution` (default `Asli`); `JobCenter.Submit` mengisinya dari `settings.VideoResolution` saat job dibuat (mengubah pengaturan tidak memengaruhi job yang sedang berjalan). Judul job mendapat akhiran ` · <preset>` bila `resizes`.

Nama output (hanya ada akhiran ukuran bila `resizes`):
- konversi: `<nama>_<preset>.<ext>` (mis. `liburan_480p.mp4`), tanpa ukuran: `<nama>.<ext>` seperti sebelumnya.
- kompres video: `<nama>_compressed_<preset>.mp4`, tanpa ukuran: `<nama>_compressed.mp4`.
- target tetap **"720p"** (Slice 720p): `<nama>_720p.mp4`, **selalu 720p** apa pun pengaturan. Catatan perubahan perilaku: dulu `scale=-2:'min(720,ih)'` (tinggi), sekarang memakai aturan sisi pendek yang sama, jadi video vertikal ikut menjadi 720 di sisi pendek. Porting ini ke Windows agar kedua platform sama.

Slice di Donut:
- Kompres video: detail ` · <preset>` ditambahkan bila bukan `asli`.
- Slice konversi video ke target `sizedTargets` memuat detail `Ukuran: <preset>` bila bukan `asli`.

---

### 2.5 Baris "Status engine" (EngineRows.swift)

Tabel di Engine & Tentang menyebut **fungsi**, bukan bahan. Logika pemasangan (`Setup.Status`, `EnginePart`) **tidak berubah**; tabel hanya lapisan tampilan murni di atasnya: `EngineRow` + `Setup.Rows(status, profile, env)` (taruh di `PutaranFile.Core`, mis. `EngineRows.cs`).

Selalu **lima baris, urutan tetap** (apa pun paketnya):

| Kind | Judul | Nama pendek (banner) | Sumber status |
|---|---|---|---|
| `Converter` | `Konverter file (filee)` | `Konverter file` | bagian `filee` |
| `Ffmpeg` | `FFmpeg (video & audio)` | `FFmpeg` | bagian `ffmpeg` (+ perintah terminal bila hilang) |
| `Python` | `Python 3.12 (runtime AI)` | `Python 3.12` | bagian `python`; `Outside` bila paket `Konversi saja` |
| `PhotoAI` | `AI Hapus Latar Foto (BiRefNet)` | `AI Hapus Latar Foto` | `EngineState(Photo).ok && ModelsState(Photo).ok`; `Outside` bila paket `Konversi saja` |
| `VideoAI` | `AI Hapus Latar Video (MatAnyone · PyTorch)` | `AI Hapus Latar Video` | `EngineState(Full).ok && ModelsState(Full).ok`; `Outside` bila paket bukan `+ Foto & Video` |

State: `Ready(inApp)`, `Missing(bytes)`, `Outside`. `Ok` = bukan `Missing` (yang di luar paket **tidak pernah** dianggap kurang, jadi tidak muncul di banner). Teks kanan (`Detail(size)`):
- `Ready(inApp: true)` → `Sudah termasuk di app`; `Ready(false)` → `Terpasang`; `Outside` → `Di luar paket ini`.
- `Missing(bytes > 0)` → `Belum terpasang · unduh ±<size>`; khusus `VideoAI`: `Belum terpasang · unduh tambahan ±<size>` (ia tambahan di atas AI foto).
- `Missing(0)` → `Belum terpasang · pasang lewat Terminal:` bila ada perintah (FFmpeg/Python), selain itu `Belum terpasang`.

Perkiraan unduhan: `Setup.DownloadBytes(profile)` dipecah menjadi bagian filee (143 MB) + `AiDownloadBytes(profile, status, env)` (rumus lama, tak berubah). `Converter` = 143 MB bila hilang; `PhotoAI` = `AiDownloadBytes(Photo)`; `VideoAI` = `max(AiDownloadBytes(Full) − AiDownloadBytes(Photo), 0)`; tiap panggilan memakai `Status(env, profile)` paket itu sendiri.

Kartu **Penyimpanan** memakai istilah yang sama, tiga baris (komponen foto digabung: model + program Python foto): `Konverter file (filee)` = `Usage.Filee`, `AI Hapus Latar Foto (BiRefNet)` = `Usage.PhotoModel + Usage.Engine`, `AI Hapus Latar Video (MatAnyone · PyTorch)` = `Usage.Video`. Tombol: `Hapus AI Video` (menggantikan "Hapus Modul Video") dan `Hapus Semua AI`.

Subteks radio **Paket engine** (`StorageProfile.Detail`):
- `Konversi saja` → `Konversi & kompres file saja. Paling ringan.`
- `+ Remove BG Foto` → `Tambah hapus latar foto otomatis (BiRefNet).`
- `+ Foto & Video` → `Tambah hapus latar foto & video (MatAnyone · PyTorch).`

Tata letak kartu **Paket engine** (0 px bergeser): tiga radio, lalu `Ruang kosong: <ukuran>` **langsung** di bawahnya, lalu satu slot status berukuran tetap (1 baris di jendela lebar, 2 di popover/Quick Setup) yang dipakai bergantian oleh `Memeriksa file AI di disk…` dan catatan hasil pindah paket (teks dipotong satu baris dengan tooltip penuh). Jangan menambah elemen yang muncul/hilang di kartu atau di kartu-kartu di bawahnya saat paket berganti.

## 3. Perubahan UI (padanan di WPF)

### 3.1 Warna aksen dan kontrol

Semua kontrol ikut aksen ungu (`#7D39EE`, mode gelap `#AE84F4`; sudah ada di `Theme.cs`). Tidak boleh ada warna biru sistem:
- **Radio "Paket engine"**: lingkaran 17 px, garis 1,4 px (`primary@38%`) bila mati; bila aktif garis 2 px aksen + titik aksen di tengah (padding 4). Jangan pakai `RadioButton` bawaan tanpa mengganti template.
- **Tombol utama** ("Siapkan Engine", "Simpan & Siapkan Engine", "Mulai Pakai", "Coba Lagi", "Pindah Paket, Simpan File AI"): isi aksen, teks gelap di aksen mode gelap (putih di `#AE84F4` hanya 2,6:1) dan putih di mode terang; ditekan = opasitas 0,82; nonaktif = 0,4. Sudut 10 (kompak: 8).
- **Tombol sekunder**: isi netral `primary@9%` (ditekan 17%), teks `primary`.
- **Tombol destruktif** hanya untuk "Ya, Hapus Permanen": `#C72626`, teks putih.
- **Segmented picker** Perangkat / Kompresi / Ketajaman / Format video menjadi deretan chip (`CCChoice`): chip terpilih isi aksen, lainnya netral. Berlaku di jendela utama dan di Quick Setup.
- Kartu drop-zone saat disorot memakai aksen app, bukan aksen sistem.

### 3.2 Setup tidak boleh menjebak

Panel penuh "Siapkan PutaranFile" yang menutup tab lain **dihapus**. Gantinya:
- **Banner ringkas** di atas Beranda (`SetupBanner`): ikon kotak, judul `Siapkan PutaranFile`, satu baris `Belum terpasang: <nama pendek yang kurang, dipisah koma> · unduh ±<n> GB` (nama pendek = `EngineRow.shortTitle`, §2.5), tombol `Detail` (membuka Engine & Tentang) dan **satu** tombol utama `Siapkan Engine`. Tampil hanya selama ada yang kurang atau instalasi berjalan; **hilang otomatis** (fade `easeOut` 130 ms; tak ada animasi lain di halaman itu) begitu semuanya terpasang. Sidebar dan semua tab tetap bisa dipakai kapan saja.
- Saat instalasi: judul tetap, subteks `Sedang memasang. Kamu tetap bisa memakai aplikasi.`, bar progres + `<label> · <n>%` + tombol `Batal`. Gagal: pesan merah + `Coba Lagi`. Dibatalkan: `Dibatalkan. Unduhan yang sudah masuk dilanjutkan saat kamu mencoba lagi.` + `Siapkan Engine`.
- Yang harus dipasang lewat terminal (FFmpeg, Python) menampilkan perintahnya + tombol `Salin`; aplikasi tidak pernah menjalankannya. Di Windows sesuaikan perintahnya (winget) tetapi pertahankan polanya.
- Popover/tray: versi `compact` (tombol di bawah teks) + tautan `Lihat Detail`.
- Quick Setup awal (`showQuickSetup`) tidak lagi mengurung: ada tombol tutup (x) di pojok kanan atas ("Tutup untuk sementara"; ditawarkan lagi sampai diselesaikan), dan klik sidebar menutupnya. Halaman di belakangnya tidak menerima klik selama dialog paket tampil.
- Halaman Engine & Tentang: kartu `Status engine` dengan lima baris tetap (§2.5; ikon centang hijau / seru oranye / strip abu-abu, nama, detail kanan, perintah terminal bila ada) + satu slot aksi di bawahnya (`SetupControls` bila ada yang kurang, selain itu `Semua yang dibutuhkan paket ini sudah siap.`; tinggi minimal 44 supaya tidak melompat). Kartu ini selalu tampil (tidak lagi bergantian dengan panel setup).

### 3.3 Kartu "Video" di tab Umum (di bawah "Hasil")

- Baris judul: `Ukuran video` di kiri; di kanan judul preset terpilih (teks aksen, atau `secondary` bila `Asli`).
- Chip 7 preset (judul pendek): `Asli 1080p 720p 480p 360p 240p 144p`.
- Petunjuk preset (§2.4).
- Bila bukan `Asli`: `Contoh: 1920×1080 → <outputSize> · vertikal 1080×1920 → <outputSize>. Rasio tetap, tidak pernah diperbesar.` (angka dari `outputSize`, bukan ditulis tangan).
- Teks lingkup (kecil, `tertiary`): `Berlaku untuk Kompres video dan konversi video ke MP4, MOV, MKV, dan WebM. GIF, audio, dan Remove BG Video tidak ikut: hasilnya tetap berukuran asli.`
- Pemisah, lalu `Format video Remove BG` (chip `VideoPreset`, sudah ada) + petunjuknya. Kartu "Hasil" sekarang hanya: lokasi simpan, tingkat kompresi, ketajaman potongan.
- Popover/tray: bagian `Ukuran Video (Kompres & Konversi)` dengan menu pilihan (`Asli (Tanpa ubah)`, `1080p`, …), petunjuk, dan teks lingkup yang sama.

### 3.4 Dialog turun paket

Spesifikasi teks dan tombol di §2.3. Tampilan: kartu 420 px maks, sudut 18, isi `windowBackground` **buram** (bukan transparan), garis 1 px `primary@14%`, bayangan 28 px; lapisan gelap `black@40%`. Berlaku di jendela utama dan popover. Menekan lapisan gelap tidak menutup dialog (hanya tombol/Esc).

---

## 4. Vektor uji (salin ke xUnit)

`VideoResolution.OutputSize(w, h)`:

| sumber | asli | 1080p | 720p | 480p | 360p | 240p | 144p |
|---|---|---|---|---|---|---|---|
| 1920x1080 | 1920x1080 | 1920x1080 | 1280x720 | 854x480 | 640x360 | 426x240 | 256x144 |
| 1080x1920 | 1080x1920 | 1080x1920 | 720x1280 | 480x854 | 360x640 | 240x426 | 144x256 |
| 3840x2160 | 3840x2160 | 1920x1080 | 1280x720 | 854x480 | 640x360 | 426x240 | 256x144 |
| 1280x720 | 1280x720 | 1280x720 | 1280x720 | 854x480 | 640x360 | 426x240 | 256x144 |
| 640x360 | 640x360 | 640x360 | 640x360 | 640x360 | 640x360 | 426x240 | 256x144 |
| 301x201 | 301x201 | 300x200 | 300x200 | 300x200 | 300x200 | 300x200 | 216x144 |
| 853x479 | 853x479 | 852x478 | 852x478 | 852x478 | 642x360 | 428x240 | 256x144 |
| 480x480 | 480x480 | 480x480 | 480x480 | 480x480 | 360x360 | 240x240 | 144x144 |
| 100x50 | 100x50 | 100x50 | 100x50 | 100x50 | 100x50 | 100x50 | 100x50 |

Baris yang paling berguna: `1920x1080 @480p = 854x480` (pembulatan ke genap terdekat, bukan potong: 852 salah), `301x201 @144p = 216x144`, `640x360 @720p` tidak diperbesar, `1080x1920 @720p = 720x1280` (sisi pendek).

Tes lain yang harus ada (nama padanan di Swift):
- `VideoResolutionTests`: `Asli` → `ScaleFilter == null`, tanpa `-vf`; tiap preset menghasilkan filter yang memuat target; audio 240p/144p; webm memakai libopus dan vp9; `+faststart` hanya mp4/mov; `Asli` untuk konversi tetap `Job.Engine == Filee`.
- `EngineRowTests` (§2.5): judul dan nama pendek, lima baris urutan tetap untuk tiap paket, `Outside` tidak dihitung kurang, `Ready`/`Missing` dan perkiraan unduhan (PyTorch hilang → hanya baris video kurang), teks `Detail`.
- `DeleteCopyTests`: kalimat dialog tahap 1/2 (nama komponen, ukuran, `featureName`, "butuh internet", "Tempat Sampah"), tombol hapus Penyimpanan, dan tidak ada kata mentah (`modul`, `library`, `bobot`, `runtime`, `cache`, `venv`) di kalimat utama.
- `EnginePackTests`: matriks 3 paket × {foto, video, campuran}; mesin belum terpasang menyembunyikan; `access == null` = paket saja; editor Donut tetap penuh; `whyNot`.
- `PackChangeTests`: simpan, batal tahap 1, batal tahap 2, hapus di tahap 2, event salah tahap diabaikan, hapus video tidak menyentuh foto, hapus foto membawa semua AI, checkout tertaut tidak pernah dihapus, `packDisk == Usage`.
- `LaunchLifecycleTests` + `WindowPlacementTests` (§2.1).
- Opsional, gated: `RealVideoSizeTests` (ffmpeg + ffprobe nyata lewat `JobCenter`; 720p dan 144p, landscape dan portrait; bersihkan file sementara).

---

## 5. Checklist verifikasi untuk sesi Windows

Kerjakan setelah porting, di PC Windows nyata (bukan hanya CI). Beri centang di PR/laporan.

### 5.1 Siklus hidup
- [ ] `PutaranFile.exe --background`: tidak ada jendela, tidak ada ikon taskbar, ikon tray ada; Task Manager CPU 0,0% setelah ±10 detik; Donut bisa dibuka dengan seret.
- [ ] Start menu / klik dua kali saat **tidak** berjalan: Control Center terbuka dan fokus.
- [ ] Peluncuran kedua saat berjalan (Start menu lagi, dan `exe` langsung): tetap **satu** proses; jendela naik ke depan, di-restore bila minimized, di Beranda bila tadinya disembunyikan.
- [ ] Login item `--background` saat aplikasi sudah berjalan: keluar diam-diam, jendela tidak muncul.
- [ ] Tombol X dengan "tetap jalan di background" **hidup**: jendela hilang, ikon taskbar hilang, proses + tray + Donut tetap, CPU 0%.
- [ ] Tombol X dengan opsi itu **mati**: proses keluar penuh; `Get-Process` tidak menemukan `PutaranFile`, `python`, `ffmpeg`, `filee` yang tertinggal.
- [ ] Geser jendela ke monitor kedua, tutup, buka lagi: posisi sama. Simpan posisi lalu cabut monitor (atau edit nilai tersimpan ke koordinat jauh, mis. x=9000): jendela muncul penuh di layar yang ada. Ukuran jendela lebih besar dari layar: diperkecil.
- [ ] Tab pertama selalu Beranda setelah jendela kembali dari tray.

### 5.2 Setup dan tampilan
- [ ] Runtime kosong (`PUTARANFILE_HOME` ke folder baru): Beranda menampilkan **banner** (`Belum terpasang: …`), bukan panel penuh; semua tab di sidebar bisa dibuka; banner hilang sendiri setelah semua modul terpasang.
- [ ] Radio Paket engine, tombol "Siapkan Engine", chip pilihan: ungu `#7D39EE` di mode terang, `#AE84F4` di mode gelap, tanpa biru sistem. Kontras teks tombol terbaca di kedua mode.
- [ ] Dark dan Light: Beranda (dengan banner), Umum (kartu Video), Engine & Tentang (+ dialog tahap 1 dan 2): ambil screenshot via self-test.

### 5.3 Paket engine dan Remove BG
- [ ] Konversi saja: Donut foto dan video tanpa irisan Remove BG; chip Beranda juga tidak ada.
- [ ] + Remove BG Foto: Donut foto punya Remove BG, Donut video tidak.
- [ ] + Foto & Video: keduanya.
- [ ] Paket besar tapi mesin belum terpasang: Remove BG tersembunyi, bukan berujung error.
- [ ] "Uji Donut": simulasi penuh dengan label `Simulasi: paketmu belum memuat ini`.
- [ ] Menu konteks Explorer "Remove BG Pro" pada file yang tak diizinkan: tidak ada job gagal; jendela muncul dengan alasannya.

### 5.4 Turun paket (pakai runtime uji dengan file AI sungguhan atau palsu yang ukurannya terukur)
- [ ] Full → Foto dengan PyTorch/MatAnyone di disk: dialog tahap 1 menampilkan komponen dan ukuran nyata.
- [ ] "Pindah Paket, Simpan File AI": paket berubah, ukuran disk **tidak** berubah, tak ada file hilang.
- [ ] "Batal" di tahap 1: paket tetap.
- [ ] "Hapus File AI untuk Hemat Ruang…" → tahap 2 → "Batal": paket tetap, **tak ada file hilang**.
- [ ] Tahap 2 → "Ya, Hapus Permanen": file hilang, paket berpindah, ruang kosong dan `Status engine` di Engine & Tentang ter-update **seketika**, tanpa membuka ulang tab.
- [ ] Foto → Core menghapus semua AI; konversi tetap jalan.
- [ ] Checkout pengembang yang tertaut tidak pernah dihapus dan error tampil.
- [ ] Naik paket atau pilih paket yang sama: tidak pernah ada dialog.

### 5.5 Ukuran video (ffprobe sungguhan, bersihkan file sementara)
- [ ] Default setelah instal bersih = `Asli`; `settings.json` lama tanpa key terbaca `Asli`; nilai tak dikenal jatuh ke `Asli`.
- [ ] Setelah memilih `720p` file `settings.json` memuat `"videoResolution": "720p"` (bukan `"p720"`).
- [ ] Konversi video 1920×1080 → MP4 di 720p dan 144p: `ffprobe -select_streams v:0 -show_entries stream=width,height` memberi 1280×720 dan 256×144; durasi sama.
- [ ] Video vertikal 1080×1920 di 720p → 720×1280.
- [ ] Video 640×360 di 720p tidak diperbesar. Video 301×201 di 144p → 216×144 (semua sisi genap).
- [ ] 240p/144p: audio AAC 96k / 64k (`ffprobe` stream audio), webm: Opus.
- [ ] Kompres video + ukuran, dan konversi ke MKV dan WebM: berhasil, nama berakhiran `_<preset>`.
- [ ] GIF, MP3, foto, dan Remove BG Video: tidak terpengaruh pengaturan ukuran.
- [ ] Slice "720p" tetap menghasilkan 720p walau pengaturan `Asli` atau `480p`.
- [ ] `dotnet test` penuh hijau, `dotnet build -c Release` bersih; tidak ada proses zombie, CPU idle 0,0%.

---

## 6. Catatan khusus macOS (jangan di-port apa adanya)

- Halaman Control Center di macOS adalah `NSHostingView` bertumpuk yang disembunyikan dengan `isHidden`; view tersembunyi **tetap menjawab hit test** dan menelan klik halaman di depannya (ada `PageStackView.hitTest` yang hanya meneruskan ke halaman aktif, plus uji regresi di self-test). Di WPF, elemen `Visibility.Collapsed`/`Hidden` tidak menerima mouse, jadi tidak ada yang perlu di-port, tapi jangan menumpuk halaman transparan yang masih `Visible` di atas halaman aktif.

- `SingleInstance` macOS memakai `DistributedNotificationCenter` dan `applicationShouldHandleReopen`; di Windows pakai mutex + pipe yang sudah ada.
- Aksi `deminiaturizeAndFocus` = `WindowState.Normal` + `Activate()` + `Topmost` toggle (trik fokus WPF) di Windows.
- Pemilihan frame jendela di macOS via `setFrameAutosaveName`; di Windows simpan sendiri (lihat §2.1.4).
- Dialog turun paket macOS adalah overlay SwiftUI; di WPF cukup `Grid` overlay pada root jendela dengan `IsHitTestVisible` yang menelan klik.
- Self-test macOS menulis screenshot ke `PUTARANFILE_SELFTEST_OUT`; Windows self-test sudah punya mekanisme sendiri: tambahkan halaman/dialog baru ke daftarnya.

---

## 7. Daftar istilah dan teks baru (copywriting): samakan 100% di Windows

Aturan bahasa yang dipakai di macOS, berlaku juga untuk teks Windows yang belum disebut di sini:
- Kalimat utama memakai nama fungsi yang dikenali orang: **AI Hapus Latar Foto**, **AI Hapus Latar Video**, **file AI**, **Konverter file**, **FFmpeg**. Nama teknis hanya di dalam kurung bila membantu: `(BiRefNet)`, `(MatAnyone · PyTorch)`, `(filee)`.
- Jangan pakai di kalimat utama: *modul*, *library (Python)*, *bobot model*, *runtime* (kecuali di dalam kurung `(runtime AI)`), *cache*, *venv*, *engine program*. Nama fitur `Remove BG` tetap dipakai untuk nama paket dan irisan Donut.
- Setiap teks yang menghapus sesuatu menyebut tiga hal: **apa** yang dihapus, **berapa** ruang (ukuran nyata, `±`), dan bahwa fiturnya **baru bisa dipakai lagi setelah diunduh ulang** (butuh internet). Tombolnya tegas (`Hapus Permanen`, `Ya, Hapus Permanen`), pembatalnya `Batal`.
- Nada: santai, lugas, tanpa bertele-tele. **Jangan diubah**: nama 6 tab (Beranda, Umum, Pintasan & Gestur, Lingkaran Donut, Tampilan, Engine & Tentang), tagline `Seret, lepas, beres.`, dan teks latar pratinjau `Evans Kano · xvierpalopo`.

| Tempat | Dulu | Sekarang |
|---|---|---|
| Kartu tab Engine & Tentang | `Status modul` | `Status engine` |
| Baris status | `Konverter filee` | `Konverter file (filee)` |
| | `ffmpeg` | `FFmpeg (video & audio)` |
| | `Python 3.12` | `Python 3.12 (runtime AI)` |
| | `Mesin AI` + `Model AI` | `AI Hapus Latar Foto (BiRefNet)` dan `AI Hapus Latar Video (MatAnyone · PyTorch)` |
| Detail baris | `Siap Pakai (Bundled)` | `Sudah termasuk di app` |
| | `Belum ada · unduh ±…` | `Belum terpasang · unduh ±…` (video: `unduh tambahan ±…`) |
| | `Tidak dipakai paket ini` | `Di luar paket ini` |
| | `Semua modul untuk paket ini sudah siap.` | `Semua yang dibutuhkan paket ini sudah siap.` |
| Banner Beranda | `Belum ada: Konverter filee, Mesin AI, Model AI · unduh ±…` | `Belum terpasang: Konverter file, AI Hapus Latar Foto · unduh ±…` |
| Subteks radio `Konversi saja` | `Konversi dan Kompres. Tanpa AI, tanpa Python.` | `Konversi & kompres file saja. Paling ringan.` |
| Subteks radio `+ Remove BG Foto` | `Hapus latar foto dengan BiRefNet. Tanpa PyTorch.` | `Tambah hapus latar foto otomatis (BiRefNet).` |
| Subteks radio `+ Foto & Video` | `Foto dan video (MatAnyone, PyTorch). Paling besar.` | `Tambah hapus latar foto & video (MatAnyone · PyTorch).` |
| Kartu Penyimpanan, baris | `Konverter filee` / `Model Foto (BiRefNet)` / `Mesin Python (Foto)` / `Modul Video (PyTorch, MatAnyone)` | `Konverter file (filee)` / `AI Hapus Latar Foto (BiRefNet)` (model + program Python foto digabung) / `AI Hapus Latar Video (MatAnyone · PyTorch)` |
| Tombol Penyimpanan | `Hapus Modul Video` | `Hapus AI Video` (`Hapus Semua AI` tetap) |
| Konfirmasi hapus (Penyimpanan) | `Hapus modul Video?` + `Membebaskan ±… Bisa dipasang lagi kapan saja…` | `Hapus AI Video?` + isi yang menyebut ukuran, "diunduh ulang lewat Siapkan Engine (butuh internet)" dan apa yang tetap jalan (§2.3) |
| Komponen di dialog turun paket | `Engine Video AI — PyTorch & MatAnyone` / `Engine Foto AI — model BiRefNet & mesin Python` | `AI Hapus Latar Video (MatAnyone · PyTorch)` / `AI Hapus Latar Foto (BiRefNet)` |
| Dialog tahap 2, judul | `Hapus permanen ±… ?` | `Hapus ±… file AI?` (isi lengkap di §2.3) |
| Catatan setelah pindah paket | `Paket pindah ke “…”. File AI (±…) tetap di disk; pindah balik tanpa unduh ulang.` | `Pindah ke “…”. File AI (±…) tetap ada; bisa balik tanpa unduh ulang.` |
| | `Paket pindah ke “…”. File AI dihapus: ±… dibebaskan.` | `Pindah ke “…”. File AI dihapus, ±… dibebaskan.` |
| Kartu Perangkat | `Foto: CPU (ONNX, lebih cepat dari CoreML)` | `Hapus latar foto: CPU (di Mac ini lebih cepat dari GPU)` (di Windows: sesuaikan bagian dalam kurung, awalan sama) |
| | `Video: GPU Apple (MPS)` | `Hapus latar video: GPU Apple (MPS)` |
| | `Encoder: VideoToolbox / x264` | `Simpan video: VideoToolbox / x264` |
| | `Foto: CPU` / `Video: CPU` / `Encoder: x264 (CPU)` | `Hapus latar foto: CPU` / `Hapus latar video: CPU` / `Simpan video: x264 (CPU)` |
| Alasan Remove BG tak tersedia | `Mesin AI <Foto\|Video> belum terpasang. Tekan Siapkan Engine di Beranda.` | `AI Hapus Latar <Foto\|Video> belum terpasang. Tekan Siapkan Engine di Beranda.` |
| Alat hilang saat job jalan | `smart-rembg` / `filee` / `ffmpeg` / `mesin AI Video` / `mesin AI Foto` belum terpasang… | `AI Hapus Latar` / `Konverter file (filee)` / `FFmpeg` / `AI Hapus Latar Video` / `AI Hapus Latar Foto` belum terpasang. Buka ikon ⊚ di menu bar lalu tekan Siapkan Engine (FFmpeg dipasang lewat Terminal). |
| Progres pemasangan | `Mengunduh filee` / `Menyiapkan skrip` / `Membuat venv Python` / `Memasang library Python` / `Memasang modul Video (PyTorch)` / `Mengunduh MatAnyone` / `Mengunduh model AI` / `Memeriksa mesin AI` | `Mengunduh konverter file` / `Menyiapkan file AI` / `Menyiapkan Python untuk AI` / `Memasang AI Foto` / `Memasang AI Video (PyTorch)` / `Mengunduh AI Video (MatAnyone)` / `Mengunduh model AI Hapus Latar` / `Memeriksa AI Hapus Latar` |
| Galat pemasangan | `Skrip mesin tidak ada di app ini…` / `Paket mesin di app ini tidak lengkap…` / `Mesin AI belum siap, model belum bisa diunduh.` / `Mengunduh filee gagal` / `Mengekstrak filee gagal` / `Mengunduh MatAnyone gagal` / `MatAnyone: ada file yang tidak terunduh.` / `Membuat venv gagal` / `Mengunduh model gagal` / `pip install gagal` / `Pemeriksaan gagal: …` | `File AI tidak ikut terpasang di app ini. Unduh ulang app-nya…` / `File AI di dalam app ini tidak lengkap. Unduh ulang app-nya.` / `AI Hapus Latar belum siap, jadi modelnya belum bisa diunduh.` / `Gagal mengunduh konverter file` / `Gagal membuka konverter file` / `Gagal mengunduh AI Video (MatAnyone)` / `Ada file AI Video yang tidak terunduh. Coba lagi.` / `Gagal menyiapkan Python untuk AI` / `Gagal mengunduh model AI` / `Gagal memasang AI Foto (pip)` · `Gagal memasang AI Video (pip)` · `Gagal memasang PyTorch (pip)` / `Pemeriksaan AI gagal: …` |
| Salinan ganda (nama di daftar) | `Model BiRefNet` / `Model MatAnyone` / `Konverter filee` / `Mesin Python v0.2.0 (venv)` | `AI Hapus Latar Foto (BiRefNet)` / `AI Hapus Latar Video (MatAnyone)` / `Konverter file (filee)` / `AI Hapus Latar versi lama (venv v0.2.0)` |
| Tab Tampilan, catatan | `Berlaku untuk jendela, Popover, dan Donut.` | `Berlaku untuk jendela, menu bar, dan Donut.` |
| Tab Lingkaran Donut, catatan | `Pratinjau menampilkan semua pilihan; Donut asli melewati format file itu sendiri dan menyembunyikan Remove BG yang belum dimuat paket engine-mu.` | `Pratinjau menampilkan semua pilihan. Donut asli hanya menampilkan yang cocok dengan jenis filenya, dan menyembunyikan Remove BG yang belum ada di paketmu.` |

PutaranFile for Windows (x64, preview)
======================================

1. Unzip anywhere you like (for example C:\Tools\PutaranFile) and run PutaranFile.exe. Keep the "bundled" folder next to it.
   Launching it opens the Control Center window (six pages). The app also lives in the notification area (the ⊚ icon, you may have to open
   the ^ overflow): left click opens the quick popover, right click has "Buka Pengaturan Lengkap…". Closing the window only hides it.
   Umum -> "Jalankan saat login" starts it silently at sign-in (tray icon only, no window; one HKCU Run value, no administrator rights).
2. Nothing else to install: Python 3.12, ffmpeg (with the NVENC / AMF / Quick Sync encoders), filee and the Remove BG model for
   photos are inside the "bundled" folder. Quick Setup shows them as "Siap Pakai (Bundled)"; review the defaults and press "Mulai Pakai".
   It all runs offline, on NVIDIA, AMD, Intel graphics and on the CPU alone.
   - PutaranFile-Windows-x64.zip (Standard): conversion, compression and Remove BG for photos. Remove BG for video is one click in the app
     (Settings or Quick Setup): it downloads PyTorch once (the CUDA build on an NVIDIA GPU, the CPU build otherwise).
   - PutaranFile-Windows-x64-Full.zip: video is inside too. On an NVIDIA GPU the app offers an optional one-click "Upgrade Video ke Akselerasi CUDA".
3. Hold Ctrl and drag a file out of Explorer: a Donut of actions appears at the cursor. Tab or the scroll wheel flips it,
   Esc cancels. Pintasan & Gestur changes the held key (Ctrl, Alt, Shift, Ctrl + Alt) and the flip key (Tab, Space, E, or none = scroll only,
   so Alt+Tab keeps switching windows).
4. Optional: right-click menu "Remove BG Pro (PutaranFile)" for photos and videos:
      Settings tab -> "Pasang ke Menu", or  powershell -ExecutionPolicy Bypass -File scripts\install-context-menu.ps1
   (current user only, no administrator rights; on Windows 11 it is under "Show more options").

Upgrading from v0.2.0
---------------------
Your settings, history and the Donut's learned order are kept. What v0.2.0 downloaded into %LOCALAPPDATA%\PutaranFile and this package
already carries (the model, filee, the Python engine) is used from the package; Settings -> Penyimpanan offers to delete the second copy.

Windows SmartScreen
-------------------
This build is not code-signed, so SmartScreen may say "Windows protected your PC". That is expected for an unsigned preview:
check the SHA-256 of the zip against SHA256SUMS.txt on the release page, then choose "More info" -> "Run anyway".
Alternatively right-click the zip -> Properties -> tick "Unblock" before unzipping.

Where things go
---------------
The runtime is in the "bundled" folder (delete the whole PutaranFile folder to remove it). Only what you add later (the Video module, MatAnyone),
your settings and history live in %LOCALAPPDATA%\PutaranFile; Settings -> Penyimpanan shows and cleans it. Nothing is written elsewhere
except the optional right-click entries (HKCU).

MatAnyone (video matting) is licensed S-Lab License 1.0: non-commercial use only. See THIRD-PARTY-NOTICES.md.

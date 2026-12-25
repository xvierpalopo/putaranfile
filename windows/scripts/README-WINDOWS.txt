PutaranFile for Windows (x64)
=============================

Start
-----
1. Installed with Setup.exe: open PutaranFile from the Start menu.
   Portable .zip: unzip it anywhere (a short path such as C:\Tools\PutaranFile is best) and run PutaranFile.exe.
   Keep the "bundled" folder next to it.
2. The app lives in the notification area near the clock (you may have to open the ^ arrow). Left click opens it.
3. Start dragging a file out of Explorer, then hold Shift: a ring of actions appears at the cursor. Drop the file on one.
   Tab or the scroll wheel turns the ring, Esc cancels. The result is a new file next to the original.

Nothing else to install: Python 3.12, FFmpeg, filee and the Remove BG model for photos are inside the "bundled" folder.
It all runs offline, on NVIDIA, AMD and Intel graphics and on the CPU alone.
- Standard: conversion, compression and Remove BG for photos. Remove BG for video is one click in the app; it downloads PyTorch once.
- Full: video is inside too. On an NVIDIA GPU the app offers an optional "Upgrade Video ke Akselerasi CUDA".

Right-click menu "Remove BG Pro (PutaranFile)"
----------------------------------------------
Setup.exe adds it unless you untick it. Portable: Pengaturan -> "Pasang ke Menu", or
   powershell -ExecutionPolicy Bypass -File scripts\install-context-menu.ps1
Current user only, no administrator rights. On Windows 11 it is under "Show more options".

Windows SmartScreen
-------------------
This build is not code-signed, so Windows may say "Windows protected your PC". Compare the SHA-256 of your download with
SHA256SUMS.txt on the release page, then choose "More info" -> "Run anyway".

Remove
------
Setup.exe: Settings -> Apps -> PutaranFile -> Uninstall. It asks whether to delete your settings and downloaded AI files too.
Portable: switch off the right-click menu and "start at login" in the app, quit it from its icon, then delete the folder.
Settings, history and what you downloaded in the app live in %LOCALAPPDATA%\PutaranFile.

Something wrong?
----------------
Logs: %LOCALAPPDATA%\PutaranFile\logs. What this copy finds on your PC:  PutaranFile.exe --doctor report.txt
Report it at https://github.com/xvierpalopo/putaranfile/issues

MatAnyone (video matting) is licensed S-Lab License 1.0: non-commercial use only. See THIRD-PARTY-NOTICES.md.

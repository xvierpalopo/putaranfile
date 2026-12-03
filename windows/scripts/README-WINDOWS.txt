PutaranFile for Windows (x64, preview)
======================================

1. Unzip anywhere you like (for example C:\Tools\PutaranFile) and run PutaranFile.exe.
   The app lives in the notification area (the ⊚ icon, you may have to open the ^ overflow). Left click opens it.
2. On first launch the Quick Setup screen asks what to install. "Konversi saja" needs nothing else; the AI packages need
   Python 3.12 and ffmpeg: the app shows the exact `winget install` commands to copy.
3. Hold Ctrl and drag a file out of Explorer: a Donut of actions appears at the cursor. Tab or the scroll wheel flips it,
   Esc cancels.
4. Optional: right-click menu "Remove BG Pro (PutaranFile)" for photos and videos:
      Settings tab -> "Pasang ke Menu", or  powershell -ExecutionPolicy Bypass -File scripts\install-context-menu.ps1
   (current user only, no administrator rights; on Windows 11 it is under "Show more options").

Windows SmartScreen
-------------------
This build is not code-signed, so SmartScreen may say "Windows protected your PC". That is expected for an unsigned preview:
check the SHA-256 of the zip against SHA256SUMS.txt on the release page, then choose "More info" -> "Run anyway".
Alternatively right-click the zip -> Properties -> tick "Unblock" before unzipping.

Where things go
---------------
Everything the app installs lives in %LOCALAPPDATA%\PutaranFile (filee, the Python venv, models). Delete that folder, or use
Settings -> Penyimpanan, to get the disk space back. Nothing is written elsewhere except the optional right-click entries (HKCU).

MatAnyone (video matting) is licensed S-Lab License 1.0: non-commercial use only. See THIRD-PARTY-NOTICES.md.

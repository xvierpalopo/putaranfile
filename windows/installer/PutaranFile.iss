; The Windows installer: one Setup.exe with the app and its whole runtime (Python, FFmpeg, filee, the AI models). Per user, no administrator rights.
;   ISCC /DAppVersion=0.4.1 /DStage=<folder with PutaranFile.exe and bundled\> /DOutName=PutaranFile-Windows-x64-Setup windows\installer\PutaranFile.iss
; Built and then really installed, used, updated and removed by .github/workflows/release.yml.
#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif
#ifndef FileVersion
  #define FileVersion "0.0.0.0"
#endif
#ifndef OutName
  #define OutName "PutaranFile-Windows-x64-Setup"
#endif
#ifndef Stage
  #error Stage is required: the folder that holds PutaranFile.exe and bundled\
#endif
#define Url "https://github.com/xvierpalopo/putaranfile"

[Setup]
; never change AppId: it is how an update finds the installed copy (Standard and Full share it, so one replaces the other)
AppId={{6E0F5B1C-3C0B-4C55-9C0E-7D39EE0A4F10}
AppName=PutaranFile
AppVersion={#AppVersion}
AppVerName=PutaranFile {#AppVersion}
AppPublisher=xvierpalopo
AppPublisherURL={#Url}
AppSupportURL={#Url}/issues
AppUpdatesURL={#Url}/releases
VersionInfoVersion={#FileVersion}
VersionInfoDescription=Pemasang PutaranFile
PrivilegesRequired=lowest
DefaultDirName={autopf}\PutaranFile
DisableDirPage=auto
DisableProgramGroupPage=yes
; the language of Windows, without asking (a question only when it is neither of the two)
ShowLanguageDialog=auto
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0.17763
WizardStyle=modern
SetupIconFile=..\PutaranFile.App\Assets\PutaranFile.ico
UninstallDisplayIcon={app}\PutaranFile.exe
UninstallDisplayName=PutaranFile
OutputBaseFilename={#OutName}
Compression=lzma2/normal
LZMANumBlockThreads=4
SolidCompression=yes
; the running copy is closed by the app itself (--quit, below): it ends its jobs properly, which the Restart Manager cannot
CloseApplications=no

[Languages]
Name: "id"; MessagesFile: "compiler:Default.isl,Indonesian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
id.TaskMenu=Tambahkan "Remove BG Pro" ke menu klik kanan foto dan video
en.TaskMenu=Add "Remove BG Pro" to the right-click menu of photos and videos
id.TaskDesktop=Buat ikon di Desktop
en.TaskDesktop=Create a Desktop icon
id.Open=Buka PutaranFile
en.Open=Open PutaranFile
id.DataQuestion=Hapus juga pengaturan, riwayat, dan file AI yang diunduh?%n%n%1%n%nPilih Tidak kalau mau memasang PutaranFile lagi nanti.
en.DataQuestion=Also delete the settings, history and downloaded AI files?%n%n%1%n%nChoose No if you plan to install PutaranFile again.
id.StillRunning=PutaranFile masih berjalan dan tidak bisa ditutup. Klik kanan ikonnya di dekat jam, pilih Keluar, lalu coba lagi.
en.StillRunning=PutaranFile is still running and could not be closed. Right-click its icon near the clock, choose Keluar, then try again.

[Tasks]
Name: "menu"; Description: "{cm:TaskMenu}"
Name: "desktop"; Description: "{cm:TaskDesktop}"; Flags: unchecked

[InstallDelete]
; an update never mixes two versions of the runtime
Type: filesandordirs; Name: "{app}\bundled"

[Files]
Source: "{#Stage}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\PutaranFile"; Filename: "{app}\PutaranFile.exe"
Name: "{autodesktop}\PutaranFile"; Filename: "{app}\PutaranFile.exe"; Tasks: desktop

[Registry]
; written by the app (right-click menu, start at login), removed with it
Root: HKCU; Subkey: "Software\Classes\SystemFileAssociations\image\shell\PutaranFileRemoveBG"; ValueType: none; Flags: uninsdeletekey dontcreatekey
Root: HKCU; Subkey: "Software\Classes\SystemFileAssociations\video\shell\PutaranFileRemoveBG"; ValueType: none; Flags: uninsdeletekey dontcreatekey
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "PutaranFile"; Flags: uninsdeletevalue dontcreatekey

[Run]
; a portable copy that runs from another folder would otherwise answer instead of the one just installed
Filename: "{app}\PutaranFile.exe"; Parameters: "--quit"; Flags: runhidden
Filename: "{app}\PutaranFile.exe"; Parameters: "--install-menu"; Flags: runhidden; Tasks: menu
Filename: "{app}\PutaranFile.exe"; Description: "{cm:Open}"; Flags: postinstall nowait skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\bundled"

[Code]
function QuitApp(): Boolean;
var Code: Integer; Exe: String;
begin
  Exe := ExpandConstant('{app}\PutaranFile.exe');
  Result := True;
  if FileExists(Exe) then
    Result := Exec(Exe, '--quit', '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if not QuitApp() then Result := CustomMessage('StillRunning');
end;

function InitializeUninstall(): Boolean;
begin
  Result := QuitApp();
  if not Result then SuppressibleMsgBox(CustomMessage('StillRunning'), mbError, MB_OK, IDOK);
end;

{ settings, history and downloaded AI files outlive the app unless the user says otherwise (a silent uninstall keeps them) }
procedure CurUninstallStepChanged(Step: TUninstallStep);
var Data: String;
begin
  if Step <> usPostUninstall then Exit;
  Data := ExpandConstant('{localappdata}\PutaranFile');
  if DirExists(Data) and (SuppressibleMsgBox(FmtMessage(CustomMessage('DataQuestion'), [Data]), mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES) then
    DelTree(Data, True, True, True);
end;

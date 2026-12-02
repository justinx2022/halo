; HALO Windows installer (built by GitHub Actions). Installs per-user, no admin needed.
[Setup]
AppName=HALO
AppVersion=1.0.0
AppPublisher=justinx2022
DefaultDirName={localappdata}\HALO
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
OutputDir=..\dist
OutputBaseFilename=HALO-Setup
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\halo.exe

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{userprograms}\HALO"; Filename: "{app}\halo.exe"
Name: "{userdesktop}\HALO"; Filename: "{app}\halo.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\halo.exe"; Description: "Launch HALO"; Flags: nowait postinstall skipifsilent

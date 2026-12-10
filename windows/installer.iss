; Inno Setup script: builds Learn-this-Setup-VERSION.exe
;   iscc /DAppVersion=1.2.0 windows\installer.iss     ->  release\Learn-this-Setup-1.2.0.exe
; Installs for the current user only (no administrator rights needed).
#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif

[Setup]
AppId={{6B0C2B1E-5C0D-4F5B-9B1E-7A1E4C3D2F10}
AppName=Learn this
AppVersion={#AppVersion}
AppPublisher=Learn this
DefaultDirName={localappdata}\Programs\Learn this
DefaultGroupName=Learn this
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=..\release
OutputBaseFilename=Learn-this-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=Learn this
CloseApplications=no

[Tasks]
Name: "startup"; Description: "Start Learn this when I sign in to Windows"

[Files]
Source: "LearnThis.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "Learn this.cmd"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{group}\Learn this"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File ""{app}\LearnThis.ps1"""; \
  WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 23
Name: "{userstartup}\Learn this"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File ""{app}\LearnThis.ps1"""; \
  WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 23; Tasks: startup

[Run]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File ""{app}\LearnThis.ps1"""; \
  WorkingDir: "{app}"; Description: "Start Learn this now"; Flags: postinstall nowait skipifsilent

[UninstallDelete]
Type: files; Name: "{userstartup}\Learn this.lnk"

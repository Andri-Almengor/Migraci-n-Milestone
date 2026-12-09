; DMS preview installer. Payload is a verified portable build, not a customer workspace.
#ifndef PayloadDir
  #error PayloadDir must be supplied by New-InstallerPackage.ps1
#endif
#ifndef BuildOutput
  #error BuildOutput must be supplied by New-InstallerPackage.ps1
#endif
[Setup]
AppId={{D8E69495-4646-43E3-ABAE-E7431F7FC1BE}
AppName=DMS XProtect Migration Manager (Preview)
AppVersion=0.9.0
AppPublisher=Digital Management Systems
DefaultDirName={autopf}\DMS\XProtect Migration Manager Preview
DefaultGroupName=DMS XProtect Migration Manager
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#BuildOutput}
OutputBaseFilename=DMS-XProtect-Migration-Manager-preview-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=DMS XProtect Migration Manager (Preview)
CloseApplications=no
RestartApplications=no
SetupLogging=yes
AllowNetworkDrive=no
AllowUNCPath=no

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Tasks]
Name: "desktopicon"; Description: "Crear acceso directo en el escritorio"; Flags: unchecked

[Icons]
Name: "{group}\DMS XProtect Migration Manager"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -STA -File ""{app}\Start-Desktop.ps1"""; WorkingDir: "{app}"
Name: "{group}\Consola de migración"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -File ""{app}\Start-Migration.ps1"""; WorkingDir: "{app}"
Name: "{group}\Guía de uso"; Filename: "{app}\docs\DESKTOP.md"
Name: "{commondesktop}\DMS XProtect Migration Manager"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -STA -File ""{app}\Start-Desktop.ps1"""; WorkingDir: "{app}"; Tasks: desktopicon

; No Run, UninstallRun, service registration or recursive UninstallDelete.
; Setup copies only application files. Runtime workspaces must be outside {app}.

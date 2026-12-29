; OM MAVTAR Stock & P&L — Single Windows Installer (Inno Setup)
; Produces ONE clean file: dist_releases\OM_MAVTAR_Stock_Setup.exe
; Backups in %USERPROFILE%\Documents\OM_MAVTAR_Backups\ are NEVER deleted on uninstall!

#define MyAppName "OM MAVTAR Stock & P&L"
#define MyAppVersion "1.3.1"
#define MyAppPublisher "OM MAVTAR"
#define MyAppExeName "embroidery_pro.exe"

[Setup]
AppId={{8F3B9D2A-7C4E-4A91-B5D6-2E8A91C4F012}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\OM MAVTAR Stock & P&L
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=..\dist_releases
OutputBaseFilename=OM_MAVTAR_Stock_Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent


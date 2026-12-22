; Tiara Windows installer (Inno Setup 7)
; Build: "C:\Program Files\Inno Setup 7\ISCC.exe" tool\windows_installer.iss
; Expects dist\Tiara-<version>-windows-x64\ to exist (flutter build windows --release output).

#define AppName "Tiara"
#define AppVersion "1.0.0"
#define AppExeName "tiara.exe"

[Setup]
SourceDir=..
AppId={{EA3A5112-9D3C-4E25-B843-C2EF94EAB94D}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Jackzion
AppPublisherURL=https://github.com/Jackzion/Tiara
AppSupportURL=https://github.com/Jackzion/Tiara
AppUpdatesURL=https://github.com/Jackzion/Tiara/releases
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=dist
OutputBaseFilename=Tiara-{#AppVersion}-windows-x64-setup
SetupIconFile=windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
VersionInfoVersion=1.0.0.0
VersionInfoProductName={#AppName}
VersionInfoDescription=Tiara Setup

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "dist\Tiara-{#AppVersion}-windows-x64\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

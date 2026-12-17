; Al-Diwan Pharmacy (Flutter desktop) - BETA installer.
; Separate AppId and folder from the installed Electron app: it never touches "C:\Program Files\Al-Diwan Pharmacy".
; User data (local database, settings) lives under %APPDATA% and is never removed by the uninstaller.
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{7B3E9A52-4C1D-4E8F-9A6B-D1A0F3B5C7E2}
AppName=Al-Diwan Pharmacy Beta
AppVersion={#AppVersion}
AppPublisher=Al-Diwan Pharmacy
DefaultDirName={autopf}\Al-Diwan Pharmacy Beta
DefaultGroupName=Al-Diwan Pharmacy Beta
DisableProgramGroupPage=yes
OutputDir=..\build\installer
OutputBaseFilename=AlDiwanPharmacyBeta-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
WizardStyle=modern
UninstallDisplayName=Al-Diwan Pharmacy Beta
UninstallDisplayIcon={app}\diwan_desktop.exe
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Al-Diwan Pharmacy Beta"; Filename: "{app}\diwan_desktop.exe"
Name: "{autodesktop}\Al-Diwan Pharmacy Beta"; Filename: "{app}\diwan_desktop.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\diwan_desktop.exe"; Description: "Launch Al-Diwan Pharmacy Beta"; Flags: nowait postinstall skipifsilent

; Note: there is intentionally no [UninstallDelete] entry for user data.

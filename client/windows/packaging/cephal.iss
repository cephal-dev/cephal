; Inno Setup script of the Windows installer (FR-11.13).
;
;   cd client
;   flutter build windows --release --build-name=1.2.0
;   iscc /DAppVersion=1.2.0 windows\packaging\cephal.iss   → build\windows\installer\cephal-1.2.0-windows-x64-setup.exe
;
; (windows/packaging/build_installer.ps1 does both steps and also makes the portable .zip.)
;
; Installed for the current user by default, in %LOCALAPPDATA%\Programs\Cephal, without administrator
; rights; the first page offers an install for all users instead. The user's notes live in
; %APPDATA%\Cephal\Cephal\data (FR-11.12), which the installer and the uninstaller never touch:
; updating or removing the app keeps the notes.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef NumericVersion
  #define NumericVersion AppVersion
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\windows\installer"
#endif

[Setup]
; Never change the AppId: it is how a new version finds the one to update.
AppId={{4A6F4519-EF10-4809-8879-FA71A940746E}
AppName=Cephal
AppVersion={#AppVersion}
AppVerName=Cephal {#AppVersion}
AppPublisher=Cephal
AppPublisherURL=https://github.com/cephal-dev/cephal
AppSupportURL=https://github.com/cephal-dev/cephal/issues
AppUpdatesURL=https://github.com/cephal-dev/cephal/releases
VersionInfoVersion={#NumericVersion}
DefaultDirName={autopf}\Cephal
DefaultGroupName=Cephal
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename=cephal-{#AppVersion}-windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\cephal.exe
UninstallDisplayName=Cephal
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Closes a running Cephal before replacing its files.
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Cephal"; Filename: "{app}\cephal.exe"
Name: "{autodesktop}\Cephal"; Filename: "{app}\cephal.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\cephal.exe"; Description: "{cm:LaunchProgram,Cephal}"; Flags: nowait postinstall skipifsilent

#ifndef BuildRoot
  #define BuildRoot "..\..\build\windows\x64\runner\Release"
#endif
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif
#ifndef ProjectRoot
  #define ProjectRoot "..\.."
#endif

#define AppName "AmitarGalleryPlayer"
#define AppExeName "amitar_gallery_player.exe"

[Setup]
AppId={{9CBACB29-5C48-4B90-9A6C-43D7D45F8D12}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Seyed Amir Mohammad Emami
AppPublisherURL=https://github.com/AmitarSAME122/Amitar-Gallery-Player
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=AmitarGalleryPlayer-{#AppVersion}-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
SetupIconFile={#ProjectRoot}\assets\icons\app-icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Uninstallable=yes
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
; Include the whole Flutter Release bundle: executable, flutter_windows.dll,
; plugin DLLs, data/flutter_assets and ICU/native assets.
Source: "{#BuildRoot}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch {#AppName}"; Flags: nowait postinstall skipifsilent

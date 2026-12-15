; ============================================================================
; Amitar Gallery Player — Direct Windows Installer
; Inno Setup 7.1.1 compatible
;
; PURPOSE
;   Open this .iss file directly in Inno Setup Compiler and press F9.
;   No PowerShell wrapper and no second Flutter build are required.
;
; EXPECTED FLUTTER RELEASE OUTPUT
;   <ProjectRoot>\build\windows\x64\runner\Release\
;       amitar_gallery_player.exe
;       flutter_windows.dll
;       data\flutter_assets\
;
; PROJECT ROOT RESOLUTION ORDER
;   1. /DProjectRoot override (if supplied by ISCC)
;   2. AMITAR_GALLERY_PLAYER_PROJECT_ROOT environment variable
;   3. Root inferred from this script's SourcePath (script in repo root,
;      tool\, or tool\installer\)
;   4. The user's previously supplied local project path
;      D:\New folder6\AmitarGalleryPlayer
;
; BUILD ROOT RESOLUTION ORDER
;   1. /DBuildRoot override (if supplied by ISCC)
;   2. AMITAR_GALLERY_PLAYER_BUILD_ROOT environment variable
;   3. Standard Flutter Windows Release output under ProjectRoot
;   4. SourcePath itself, if this script is placed beside the release files
;
; All path checks happen at COMPILATION time. The installed application does
; not need access to the developer's repository or build folder.
; ============================================================================

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#ifndef AppVersionInfo
  #define AppVersionInfo "1.0.0.0"
#endif

#define AppName "AmitarGalleryPlayer"
#define AppDisplayName "Amitar Gallery Player"
#define AppExeName "amitar_gallery_player.exe"
#define AppPublisher "Seyed Amir Mohammad Emami"
#define AppURL "https://github.com/AmitarSAME122/Amitar-Gallery-Player"

; ---------------------------------------------------------------------------
; Resolve the repository root.
; SourcePath is the directory containing the root .iss script, not the current
; working directory of Inno Setup. This makes GUI compilation deterministic.
; ---------------------------------------------------------------------------
#ifndef ProjectRoot
  #define EnvProjectRoot GetEnv("AMITAR_GALLERY_PLAYER_PROJECT_ROOT")

  #if (EnvProjectRoot != "") && (FileExists(AddBackslash(EnvProjectRoot) + "pubspec.yaml") != 0)
    #define ProjectRoot EnvProjectRoot
  #elif FileExists(AddBackslash(SourcePath) + "pubspec.yaml") != 0
    #define ProjectRoot SourcePath
  #elif FileExists(AddBackslash(SourcePath) + "..\pubspec.yaml") != 0
    #define ProjectRoot AddBackslash(SourcePath) + ".."
  #elif FileExists(AddBackslash(SourcePath) + "..\..\pubspec.yaml") != 0
    #define ProjectRoot AddBackslash(SourcePath) + "..\.."
  #elif FileExists(AddBackslash(SourcePath) + "..\..\..\pubspec.yaml") != 0
    #define ProjectRoot AddBackslash(SourcePath) + "..\..\.."
  #elif FileExists("D:\New folder6\AmitarGalleryPlayer\pubspec.yaml") != 0
    #define ProjectRoot "D:\New folder6\AmitarGalleryPlayer"
  #else
    #error Project root not found. Put this ISS file in the repository's tool\installer folder, or set AMITAR_GALLERY_PLAYER_PROJECT_ROOT to the folder containing pubspec.yaml.
  #endif
#endif

; ---------------------------------------------------------------------------
; Resolve the exact output produced by `flutter build windows`.
; The canonical Flutter output path is build\windows\x64\runner\Release.
; ---------------------------------------------------------------------------
#ifndef BuildRoot
  #define EnvBuildRoot GetEnv("AMITAR_GALLERY_PLAYER_BUILD_ROOT")

  #if (EnvBuildRoot != "") && (FileExists(AddBackslash(EnvBuildRoot) + AppExeName) != 0) && (FileExists(AddBackslash(EnvBuildRoot) + "flutter_windows.dll") != 0) && (DirExists(AddBackslash(EnvBuildRoot) + "data\flutter_assets") != 0)
    #define BuildRoot EnvBuildRoot
  #elif (FileExists(AddBackslash(ProjectRoot) + "build\windows\x64\runner\Release\" + AppExeName) != 0) && (FileExists(AddBackslash(ProjectRoot) + "build\windows\x64\runner\Release\flutter_windows.dll") != 0) && (DirExists(AddBackslash(ProjectRoot) + "build\windows\x64\runner\Release\data\flutter_assets") != 0)
    #define BuildRoot AddBackslash(ProjectRoot) + "build\windows\x64\runner\Release"
  #elif (FileExists(AddBackslash(ProjectRoot) + "build\windows\x64\Release\" + AppExeName) != 0) && (FileExists(AddBackslash(ProjectRoot) + "build\windows\x64\Release\flutter_windows.dll") != 0) && (DirExists(AddBackslash(ProjectRoot) + "build\windows\x64\Release\data\flutter_assets") != 0)
    #define BuildRoot AddBackslash(ProjectRoot) + "build\windows\x64\Release"
  #elif (FileExists(AddBackslash(ProjectRoot) + "build\windows\runner\Release\" + AppExeName) != 0) && (FileExists(AddBackslash(ProjectRoot) + "build\windows\runner\Release\flutter_windows.dll") != 0) && (DirExists(AddBackslash(ProjectRoot) + "build\windows\runner\Release\data\flutter_assets") != 0)
    #define BuildRoot AddBackslash(ProjectRoot) + "build\windows\runner\Release"
  #elif (FileExists(AddBackslash(SourcePath) + AppExeName) != 0) && (FileExists(AddBackslash(SourcePath) + "flutter_windows.dll") != 0) && (DirExists(AddBackslash(SourcePath) + "data\flutter_assets") != 0)
    #define BuildRoot SourcePath
  #else
    #error Flutter Windows Release output was not found. Expected build\windows\x64\runner\Release under the detected ProjectRoot. Run `flutter build windows` first, then compile this ISS directly. Alternatively set AMITAR_GALLERY_PLAYER_BUILD_ROOT to the exact folder containing amitar_gallery_player.exe.
  #endif
#endif

; Final safety checks for explicit /DBuildRoot overrides.
#if FileExists(AddBackslash(BuildRoot) + AppExeName) == 0
  #error BuildRoot does not contain amitar_gallery_player.exe. BuildRoot must be the folder itself, not the EXE filename.
#endif
#if FileExists(AddBackslash(BuildRoot) + "flutter_windows.dll") == 0
  #error BuildRoot is incomplete: flutter_windows.dll is missing.
#endif
#if DirExists(AddBackslash(BuildRoot) + "data\flutter_assets") == 0
  #error BuildRoot is incomplete: data\flutter_assets is missing.
#endif

#ifndef OutputDir
  #define OutputDir AddBackslash(ProjectRoot) + "dist"
#endif

#ifndef InstallerAssets
  #define InstallerAssets AddBackslash(ProjectRoot) + "assets\installer"
#endif

; ============================================================================
; SETUP
; ============================================================================

[Setup]
AppId={{9CBACB29-5C48-4B90-9A6C-43D7D45F8D12}
AppName={#AppDisplayName}
AppVersion={#AppVersion}
AppVerName={#AppDisplayName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}/releases

VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppDisplayName} Windows Installer
VersionInfoProductName={#AppDisplayName}
VersionInfoProductVersion={#AppVersion}
VersionInfoVersion={#AppVersionInfo}

DefaultDirName={autopf}\AmitarGalleryPlayer
DefaultGroupName={#AppDisplayName}
DisableProgramGroupPage=yes
DisableWelcomePage=no
DisableDirPage=no
DisableReadyPage=no
DisableFinishedPage=no

MinVersion=10.0.17763
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin

OutputDir={#OutputDir}
OutputBaseFilename=AmitarGalleryPlayer-{#AppVersion}-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes

WizardStyle=modern dynamic windows11
WizardImageStretch=yes
WizardKeepAspectRatio=yes
SetupLogging=yes

Uninstallable=yes
UninstallDisplayName={#AppDisplayName} {#AppVersion}
UninstallDisplayIcon={app}\{#AppExeName}
CloseApplications=yes
RestartApplications=no
AlwaysRestart=no
RestartIfNeededByRun=no

; Optional app icon from the repository.
#if FileExists(AddBackslash(ProjectRoot) + "assets\icons\app-icon.ico") != 0
SetupIconFile={#ProjectRoot}\assets\icons\app-icon.ico
#endif

; Optional light/dark artwork. Missing artwork never prevents compilation.
#if FileExists(AddBackslash(InstallerAssets) + "wizard-banner.bmp") != 0
WizardImageFile={#InstallerAssets}\wizard-banner.bmp
#endif
#if FileExists(AddBackslash(InstallerAssets) + "wizard-banner-dark.bmp") != 0
WizardImageFileDynamicDark={#InstallerAssets}\wizard-banner-dark.bmp
#endif
#if FileExists(AddBackslash(InstallerAssets) + "wizard-small.bmp") != 0
WizardSmallImageFile={#InstallerAssets}\wizard-small.bmp
#endif
#if FileExists(AddBackslash(InstallerAssets) + "wizard-small-dark.bmp") != 0
WizardSmallImageFileDynamicDark={#InstallerAssets}\wizard-small-dark.bmp
#endif

; The license page is included only when the repository has a LICENSE file.
#if FileExists(AddBackslash(ProjectRoot) + "LICENSE") != 0
LicenseFile={#ProjectRoot}\LICENSE
#endif

; ============================================================================
; LANGUAGES AND TEXT
; ============================================================================

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
english.ModeCaption=Installation Mode
english.ModeDescription=Choose how you want to install Amitar Gallery Player.
english.ModeSubCaption=Simple installation uses recommended settings. Advanced installation lets you choose the destination folder and shortcuts.
english.SimpleMode=Simple (recommended)
english.AdvancedMode=Advanced (customize installation)
english.StartMenuTask=Create a Start Menu shortcut
english.DesktopTask=Create a desktop shortcut
english.LaunchApp=Launch Amitar Gallery Player
english.UninstallStatus=Removing Amitar Gallery Player...
english.UninstallDone=Amitar Gallery Player has been uninstalled.
english.FooterText=Made with ❤ by Seyed Amir Mohammad Emami

; ============================================================================
; TASKS AND FILES
; ============================================================================

[Tasks]
Name: "startmenu"; Description: "{cm:StartMenuTask}"; GroupDescription: "Additional shortcuts:"; Flags: checkedonce
Name: "desktopicon"; Description: "{cm:DesktopTask}"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "{#BuildRoot}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; ============================================================================
; SHORTCUTS AND POST-INSTALL
; ============================================================================

[Icons]
Name: "{group}\{#AppDisplayName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: startmenu
Name: "{group}\Uninstall {#AppDisplayName}"; Filename: "{uninstallexe}"; Tasks: startmenu
Name: "{autodesktop}\{#AppDisplayName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchApp}"; Flags: nowait postinstall skipifsilent

; ============================================================================
; PASCAL SCRIPT
; ============================================================================

[Code]
var
  ModePage: TInputOptionWizardPage;

procedure WriteInstallerLog(const MessageText: String);
begin
  Log('[AmitarGalleryPlayer] ' + MessageText);
end;

procedure InitializeWizard;
begin
  WriteInstallerLog('Setup initialized.');
  WriteInstallerLog('Version: {#AppVersion}');
  WriteInstallerLog('Release bundle: {#BuildRoot}');

  #if FileExists(AddBackslash(ProjectRoot) + "LICENSE") != 0
  ModePage := CreateInputOptionPage(
    wpLicense,
    ExpandConstant('{cm:ModeCaption}'),
    ExpandConstant('{cm:ModeDescription}'),
    ExpandConstant('{cm:ModeSubCaption}'),
    True,
    False);
  #else
  ModePage := CreateInputOptionPage(
    wpWelcome,
    ExpandConstant('{cm:ModeCaption}'),
    ExpandConstant('{cm:ModeDescription}'),
    ExpandConstant('{cm:ModeSubCaption}'),
    True,
    False);
  #endif

  ModePage.Add(ExpandConstant('{cm:SimpleMode}'));
  ModePage.Add(ExpandConstant('{cm:AdvancedMode}'));
  ModePage.Values[0] := True;

  WizardForm.BeveledLabel.Caption := ExpandConstant('{cm:FooterText}');
  WizardForm.BeveledLabel.Font.Size := 8;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if Assigned(ModePage) and ModePage.Values[0] then
  begin
    if (PageID = wpSelectDir) or (PageID = wpSelectTasks) then
      Result := True;
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if Assigned(ModePage) and (CurPageID = ModePage.ID) then
  begin
    if (ModePage.SelectedValueIndex < 0) then
    begin
      MsgBox('Select an installation mode to continue.', mbError, MB_OK);
      Result := False;
      Exit;
    end;
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  WizardForm.BeveledLabel.Caption := ExpandConstant('{cm:FooterText}');
  case CurPageID of
    wpWelcome: WriteInstallerLog('Welcome page displayed.');
    wpLicense: WriteInstallerLog('License page displayed.');
    wpSelectDir: WriteInstallerLog('Destination page displayed.');
    wpSelectTasks: WriteInstallerLog('Shortcut options displayed.');
    wpReady: WriteInstallerLog('Ready page displayed.');
    wpInstalling: WriteInstallerLog('Installation started.');
    wpFinished: WriteInstallerLog('Installation finished.');
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  case CurStep of
    ssInstall:
    begin
      WriteInstallerLog('Copying application files to ' + ExpandConstant('{app}'));
    end;
    ssPostInstall:
    begin
      WriteInstallerLog('Application files installed successfully.');
    end;
    ssDone:
    begin
      WriteInstallerLog('Setup completed.');
    end;
  end;
end;

procedure InitializeUninstallProgressForm;
begin
  UninstallProgressForm.Caption := '{#AppDisplayName} {#AppVersion} - Uninstall';
  UninstallProgressForm.StatusLabel.Caption := ExpandConstant('{cm:UninstallStatus}');
  UninstallProgressForm.BeveledLabel.Caption := ExpandConstant('{cm:FooterText}');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  case CurUninstallStep of
    usUninstall:
      Log('[AmitarGalleryPlayer] Uninstallation started.');
    usPostUninstall:
    begin
      Log('[AmitarGalleryPlayer] Uninstallation completed.');
      UninstallProgressForm.StatusLabel.Caption := ExpandConstant('{cm:UninstallDone}');
    end;
  end;
end;

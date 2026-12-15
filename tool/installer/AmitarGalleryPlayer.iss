; ====================================================================
;  Amitar Gallery Player — Inno Setup 7 Installer Script
;  Final Edition
;
;  Requires Inno Setup 7.0 or later.
;
;  Key features:
;    • Auto light/dark theme via WizardStyle=modern dynamic
;    • Separate dark-mode images via *DynamicDark directives
;    • Simple / Advanced installation modes
;    • Full shortcut management (Desktop & Start Menu)
;    • Custom uninstaller title & icon
;    • "View Details" button during installation
;    • Bilingual footer (English / Persian)
; ====================================================================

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
#ifndef InstallerAssets
  #define InstallerAssets ProjectRoot + "\assets\installer"
#endif

#define AppName      "AmitarGalleryPlayer"
#define AppExeName   "amitar_gallery_player.exe"
#define AppPublisher "Seyed Amir Mohammad Emami"
#define AppURL       "https://github.com/AmitarSAME122/Amitar-Gallery-Player"

[Setup]
; --- Identity -------------------------------------------------------
AppId={{9CBACB29-5C48-4B90-9A6C-43D7D45F8D12}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}/releases
VersionInfoVersion={#AppVersion}
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} Setup
VersionInfoProductName={#AppName}
VersionInfoProductVersion={#AppVersion}

; --- Requirements ---------------------------------------------------
MinVersion=10.0.17763

; --- Install location -----------------------------------------------
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

; --- Output ---------------------------------------------------------
OutputDir={#OutputDir}
OutputBaseFilename=AmitarGalleryPlayer-{#AppVersion}-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes

; --- Theme: auto light/dark, modern look ----------------------------
;  Inno Setup 7 natively adapts to Windows light/dark mode.
;  windows11 style gives a cleaner, more modern light appearance.
WizardStyle=modern dynamic windows11

; --- Branding (auto-skipped if file is missing) ---------------------
#ifexist ProjectRoot + "\assets\icons\app-icon.ico"
SetupIconFile={#ProjectRoot}\assets\icons\app-icon.ico
#endif

; Wizard banner: light + dark variants
#ifexist InstallerAssets + "\wizard-banner.bmp"
WizardImageFile={#InstallerAssets}\wizard-banner.bmp
WizardImageStretch=yes
#endif
#ifexist InstallerAssets + "\wizard-banner-dark.bmp"
WizardImageFileDynamicDark={#InstallerAssets}\wizard-banner-dark.bmp
#endif

; Wizard small icon: light + dark variants
#ifexist InstallerAssets + "\wizard-small.bmp"
WizardSmallImageFile={#InstallerAssets}\wizard-small.bmp
#endif
#ifexist InstallerAssets + "\wizard-small-dark.bmp"
WizardSmallImageFileDynamicDark={#InstallerAssets}\wizard-small-dark.bmp
#endif

; --- License (auto-skipped if missing) ------------------------------
#ifexist ProjectRoot + "\LICENSE"
LicenseFile={#ProjectRoot}\LICENSE
#endif

; --- Uninstall / cleanup --------------------------------------------
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName} {#AppVersion}
Uninstallable=yes
CloseApplications=yes
RestartApplications=no
UninstallFileDescription={#AppName} Uninstaller

; --- Languages ------------------------------------------------------
[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
; Uncomment after installing Persian.isl into <Inno Setup 7>\Languages\
; Name: "farsi"; MessagesFile: "compiler:Languages\Persian.isl"

; --- Custom translatable strings ------------------------------------
[CustomMessages]
english.FooterText=Made with ❤ by Seyed Amir Mohammad Emami
farsi.FooterText=ساخته شده با ❤ توسط سید امیر محمد امامی
english.DetailsBtnCaption=View Details
farsi.DetailsBtnCaption=مشاهده جزئیات
english.DetailsPageCaption=Installation Details
farsi.DetailsPageCaption=جزئیات نصب
english.DetailsPageDescription=The following operations are being performed:
farsi.DetailsPageDescription=عملیات زیر در حال انجام است:

; --- Tasks (shortcut management) ------------------------------------
[Tasks]
Name: "startmenu";   Description: "{cm:CreateStartMenuIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: checkedonce
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}";   GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

; --- Files ----------------------------------------------------------
[Files]
Source: "{#BuildRoot}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; --- Shortcuts ------------------------------------------------------
[Icons]
Name: "{group}\{#AppName}";            Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: startmenu
Name: "{group}\Uninstall {#AppName}";  Filename: "{uninstallexe}";        Tasks: startmenu
Name: "{autodesktop}\{#AppName}";      Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

; --- Post-install ---------------------------------------------------
[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch {#AppName}"; Flags: nowait postinstall skipifsilent

; ====================================================================
;  Code section
; ====================================================================
[Code]
var
  ModePage: TInputOptionWizardPage;
  FooterLabel: TNewStaticText;
  DetailsPage: TOutputProgressWizardPage;
  DetailsBtn: TNewButton;
  DetailsList: TNewListBox;
  InstallLog: TStringList;

{ ====================================================================
  INSTALLER: INITIALIZATION
  ==================================================================== }
procedure InitializeWizard;
begin
  { --- Detailed progress page (hidden by default) --- }
  DetailsPage := CreateOutputProgressPage(
    ExpandConstant('{cm:DetailsPageCaption}'),
    ExpandConstant('{cm:DetailsPageDescription}'));
  DetailsPage.SetProgress(0, 0);

  DetailsList := TNewListBox.Create(DetailsPage);
  DetailsList.Parent := DetailsPage;
  DetailsList.Left := ScaleX(8);
  DetailsList.Top := DetailsPage.DescriptionLabel.Top + DetailsPage.DescriptionLabel.Height + ScaleY(8);
  DetailsList.Width := DetailsPage.ClientWidth - ScaleX(16);
  DetailsList.Height := DetailsPage.ClientHeight - DetailsList.Top - ScaleY(8);
  DetailsList.Anchors := [akLeft, akTop, akRight, akBottom];
  DetailsList.TabStop := False;

  { --- "View Details" button on the Preparing page --- }
  DetailsBtn := TNewButton.Create(WizardForm);
  DetailsBtn.Parent := WizardForm.PreparingPage;
  DetailsBtn.Left := ScaleX(8);
  DetailsBtn.Top := WizardForm.PreparingPage.StatusLabel.Top +
                    WizardForm.PreparingPage.StatusLabel.Height + ScaleY(16);
  DetailsBtn.Width := ScaleX(110);
  DetailsBtn.Height := ScaleY(26);
  DetailsBtn.Caption := ExpandConstant('{cm:DetailsBtnCaption}');
  DetailsBtn.OnClick := @DetailsBtnClick;

  { --- Simple / Advanced mode selector --- }
  ModePage := CreateInputOptionPage(wpWelcome,
    'Installation Mode',
    'Choose how you want to install {#AppName}.',
    'Simple uses the recommended defaults. Advanced lets you pick the destination folder, components, and shortcuts.',
    True, False);
  ModePage.Add('Simple (recommended)');
  ModePage.Add('Advanced (customize everything)');
  ModePage.Values[0] := True;

  { --- Minimal footer (theme-aware, no hard-coded colour) --- }
  FooterLabel := TNewStaticText.Create(WizardForm);
  FooterLabel.Parent     := WizardForm;
  FooterLabel.AutoSize   := False;
  FooterLabel.Left       := ScaleX(12);
  FooterLabel.Top        := WizardForm.NextButton.Top + ScaleY(5);
  FooterLabel.Width      := WizardForm.BackButton.Left - ScaleX(24);
  FooterLabel.Height     := ScaleY(14);
  FooterLabel.Layout     := tlCenter;
  FooterLabel.Alignment  := taLeftJustify;
  FooterLabel.Font.Size  := 8;
  FooterLabel.Caption    := ExpandConstant('{cm:FooterText}');
  // Font.Color is left at default: transparent under custom styles,
  // so it automatically uses the correct foreground colour.
end;

{ ====================================================================
  DETAILS BUTTON CLICK
  ==================================================================== }
procedure DetailsBtnClick(Sender: TObject);
begin
  DetailsPage.Show;
  if Assigned(InstallLog) and (InstallLog.Count > 0) then
    DetailsList.Items.Assign(InstallLog);
end;

{ ====================================================================
  LOG INSTALL STEPS
  ==================================================================== }
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
  begin
    if not Assigned(InstallLog) then
      InstallLog := TStringList.Create;
    InstallLog.Clear;
    InstallLog.Add('Starting installation...');
  end
  else if CurStep = ssPostInstall then
  begin
    if Assigned(InstallLog) then
      InstallLog.Add('Installation completed successfully.');
  end;
end;

{ ====================================================================
  PAGE CHANGE HANDLER
  ==================================================================== }
procedure CurPageChanged(CurPageID: Integer);
begin
  if Assigned(FooterLabel) then
    FooterLabel.Caption := ExpandConstant('{cm:FooterText}');

  if Assigned(DetailsBtn) then
    DetailsBtn.Visible := (CurPageID = wpPreparing);

  if (CurPageID <> wpPreparing) and Assigned(DetailsPage) then
    DetailsPage.Hide;
end;

{ ====================================================================
  SKIP PAGES IN SIMPLE MODE
  ==================================================================== }
function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if ModePage.Values[0] then
  begin
    if (PageID = wpSelectDir) or (PageID = wpSelectComponents) or (PageID = wpSelectTasks) then
      Result := True;
  end;
end;

{ ====================================================================
  UNINSTALLER: CUSTOM TITLE
  ==================================================================== }
procedure InitializeUninstallProgressForm;
begin
  UninstallProgressForm.Caption := '{#AppName} {#AppVersion} — Uninstall';
end;

{ ====================================================================
  UNINSTALLER: STATUS UPDATES
  ==================================================================== }
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    UninstallProgressForm.StatusLabel.Caption := 'Removing ' + '{#AppName}' + '...'
  else if CurUninstallStep = usPostUninstall then
    UninstallProgressForm.StatusLabel.Caption := 'Uninstallation complete.';
end;

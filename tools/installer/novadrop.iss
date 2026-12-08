; Inno Setup 6 script for NovaDrop (Windows x64)
; Build via tools\build-release.ps1 or:
;   ISCC.exe /DMyAppVersion=1.0.0 /DStageDir=..\..\dist\novadrop-1.0.0 tools\installer\novadrop.iss

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

#ifndef StageDir
  #define StageDir "..\..\dist\novadrop-" + MyAppVersion
#endif

#define MyAppName "NovaDrop"
#define MyAppPublisher "NovaDrop Contributors"
#define MyAppURL "https://github.com/novadrop/novadrop"
#define MyAppExeName "novadrop_ui.exe"
#define MyRunValueName "NovaDrop"

[Setup]
AppId={{8F9F4A5E-6D6A-4F86-9E6A-0C9B5D2E41C7}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
AllowNoIcons=yes
LicenseFile=..\..\LICENSE
OutputDir=..\..\dist
OutputBaseFilename=novadrop-{#MyAppVersion}-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
SetupIconFile=assets\setup.ico
WizardImageFile=assets\wizard-large.bmp,assets\wizard-large@2x.bmp
WizardSmallImageFile=assets\wizard-small.bmp,assets\wizard-small@2x.bmp
ShowLanguageDialog=yes
LanguageDetectionMethod=none
UsePreviousLanguage=no
UninstallDisplayIcon={app}\{#MyAppExeName}
CloseApplications=yes
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "bangla"; MessagesFile: "compiler:Default.isl,Bangla.isl"
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl,Arabic.isl"
Name: "hindi"; MessagesFile: "compiler:Default.isl,Hindi.isl"
Name: "urdu"; MessagesFile: "compiler:Default.isl,Urdu.isl"

[CustomMessages]
english.AdditionalIcons=Additional shortcuts:
english.CreateDesktopIcon=Create a &desktop icon
english.StartWithWindows=Start NovaDrop with &Windows (minimized to tray)
english.RegisterBrowser=&Register browser integration (Chrome, Edge, Brave, Firefox)
english.AssociateTorrents=&Associate magnet: links and .torrent files
english.AllowTorrentFirewall=Allow torrent connections through Windows Firewall (needs administrator rights)
english.LaunchProgram=Launch %1
english.ComponentCore=NovaDrop application
english.ComponentVideoTools=Video downloads (yt-dlp and ffmpeg)
english.VideoToolsDownloadTitle=Downloading video tools
english.VideoToolsDownloadSubtitle=Downloading yt-dlp and ffmpeg (about 90 MB) into your user data folder...
english.VideoToolsDownloadFailed=Video tools could not be downloaded. You can install them later from the app.
english.TypeFull=Full installation
english.TypeCompact=Core application only
english.TypeCustom=Custom installation

[Types]
Name: "full"; Description: "{cm:TypeFull}"
Name: "compact"; Description: "{cm:TypeCompact}"
Name: "custom"; Description: "{cm:TypeCustom}"; Flags: iscustom

[Components]
Name: "main"; Description: "{cm:ComponentCore}"; Types: full compact custom; Flags: fixed
Name: "videotools"; Description: "{cm:ComponentVideoTools}"; Types: full

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "autostart"; Description: "{cm:StartWithWindows}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "registerbrowser"; Description: "{cm:RegisterBrowser}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "associatetorrents"; Description: "{cm:AssociateTorrents}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "firewalltorrent"; Description: "{cm:AllowTorrentFirewall}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked; Check: IsAdminInstallMode

[Files]
; Go binaries: daemon, CLI, browser native messaging host, MCP server
Source: "{#StageDir}\novadropd.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\novadrop.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\nmhost.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\novadrop-mcp.exe"; DestDir: "{app}"; Flags: ignoreversion

; Flutter Windows desktop application and runtime assets
Source: "{#StageDir}\novadrop_ui.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs

; Browser extension (MV3) and external tools README (never bundles ffmpeg/yt-dlp)
Source: "{#StageDir}\extension\*"; DestDir: "{app}\extension"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: main
Source: "{#StageDir}\tools\README.txt"; DestDir: "{app}\tools"; Flags: ignoreversion skipifsourcedoesntexist; Components: main

; Metadata
Source: "{#StageDir}\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\VERSION"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; IconIndex: 0; AppUserModelID: "NovaDrop.Desktop"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"; IconFilename: "{app}\{#MyAppExeName}"; IconIndex: 0
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; IconIndex: 0; AppUserModelID: "NovaDrop.Desktop"; Tasks: desktopicon

[Registry]
; Optional: start minimized to system tray at Windows sign-in
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#MyRunValueName}"; ValueData: """{app}\{#MyAppExeName}"" --minimized"; Tasks: autostart; Flags: uninsdeletevalue

; Optional: magnet: protocol handler (per-user HKCU\Software\Classes)
Root: HKCU; Subkey: "Software\Classes\magnet"; ValueType: string; ValueName: ""; ValueData: "URL:Magnet Protocol"; Tasks: associatetorrents; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\magnet"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""; Tasks: associatetorrents
Root: HKCU; Subkey: "Software\Classes\magnet\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"",0"; Tasks: associatetorrents
Root: HKCU; Subkey: "Software\Classes\magnet\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\novadrop.exe"" add ""%1"""; Tasks: associatetorrents

; Optional: .torrent file association (per-user HKCU\Software\Classes)
Root: HKCU; Subkey: "Software\Classes\.torrent"; ValueType: string; ValueName: ""; ValueData: "NovaDrop.Torrent"; Tasks: associatetorrents; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\NovaDrop.Torrent"; ValueType: string; ValueName: ""; ValueData: "BitTorrent Metainfo File"; Tasks: associatetorrents; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\NovaDrop.Torrent\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"",0"; Tasks: associatetorrents
Root: HKCU; Subkey: "Software\Classes\NovaDrop.Torrent\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\novadrop.exe"" add ""%1"""; Tasks: associatetorrents

[Run]
Filename: "{sys}\ie4uinit.exe"; Parameters: "-show"; Flags: runhidden skipifdoesntexist
Filename: "{app}\nmhost.exe"; Parameters: "--register"; Flags: runhidden waituntilterminated; Tasks: registerbrowser
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""NovaDrop torrent"" dir=in action=allow program=""{app}\novadropd.exe"" enable=yes profile=private"; Flags: runhidden waituntilterminated; Tasks: firewalltorrent; Check: IsAdminInstallMode
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\nmhost.exe"; Parameters: "--unregister"; Flags: runhidden waituntilterminated; RunOnceId: "NovaDropUnregisterNMHost"
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""NovaDrop torrent"""; Flags: runhidden waituntilterminated; Check: IsAdminInstallMode; RunOnceId: "NovaDropRemoveFirewallRule"

[UninstallDelete]
Type: filesandordirs; Name: "{app}\data"
Type: filesandordirs; Name: "{app}\extension"
Type: filesandordirs; Name: "{app}\tools"
Type: files; Name: "{app}\native_assets.json"
Type: dirifempty; Name: "{app}"

[Code]
var
  DownloadPage: TDownloadWizardPage;
  VideoToolsDownloaded: Boolean;

procedure KillByName(const Name: String);
var
  ResultCode: Integer;
begin
  Exec(
    ExpandConstant('{sys}\taskkill.exe'),
    '/F /T /IM ' + Name,
    '',
    SW_HIDE,
    ewWaitUntilTerminated,
    ResultCode
  );
end;

procedure StopNovaDrop;
begin
  KillByName('novadrop_ui.exe');
  KillByName('nmhost.exe');
  KillByName('novadrop-mcp.exe');
  KillByName('novadropd.exe');
  Sleep(1500);
  KillByName('novadropd.exe');
end;

function InitializeSetup(): Boolean;
begin
  StopNovaDrop;
  Result := True;
end;

function InitializeUninstall(): Boolean;
begin
  StopNovaDrop;
  Result := True;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    StopNovaDrop;
    DelTree(ExpandConstant('{userappdata}\NovaDrop'), True, True, True);
    DelTree(ExpandConstant('{userappdata}\com.novadrop'), True, True, True);
    RegDeleteValue(
      HKCU,
      'Software\Microsoft\Windows\CurrentVersion\Run',
      '{#MyRunValueName}'
    );
    DeleteFile(ExpandConstant('{app}\novadropd.exe'));
    RemoveDir(ExpandConstant('{app}'));
  end;
end;

procedure InitializeWizard;
begin
  VideoToolsDownloaded := False;
  DownloadPage := CreateDownloadPage(
    ExpandConstant('{cm:VideoToolsDownloadTitle}'),
    ExpandConstant('{cm:VideoToolsDownloadSubtitle}'),
    nil
  );
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (CurPageID = wpReady) and WizardIsComponentSelected('videotools') then
  begin
    DownloadPage.Clear;
    DownloadPage.Add(
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe',
      'yt-dlp.exe',
      ''
    );
    DownloadPage.Add(
      'https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl.zip',
      'ffmpeg-master-latest-win64-gpl.zip',
      ''
    );
    DownloadPage.Show;
    try
      try
        DownloadPage.Download;
        VideoToolsDownloaded := True;
      except
        VideoToolsDownloaded := False;
        if not DownloadPage.AbortedByUser then
        begin
          SuppressibleMsgBox(
            ExpandConstant('{cm:VideoToolsDownloadFailed}'),
            mbInformation,
            MB_OK,
            IDOK
          );
        end;
        // Never abort setup when optional video tools fail to download.
        Result := True;
      end;
    finally
      DownloadPage.Hide;
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ToolsDir, TmpYtDlp, TmpZip, PsCmd: String;
  ResultCode: Integer;
begin
  if (CurStep = ssPostInstall) and VideoToolsDownloaded then
  begin
    ToolsDir := ExpandConstant('{userappdata}\NovaDrop\tools');
    TmpYtDlp := ExpandConstant('{tmp}\yt-dlp.exe');
    TmpZip := ExpandConstant('{tmp}\ffmpeg-master-latest-win64-gpl.zip');

    if ForceDirectories(ToolsDir) then
    begin
      if FileExists(TmpYtDlp) then
      begin
        FileCopy(TmpYtDlp, ToolsDir + '\yt-dlp.exe', False);
        DeleteFile(TmpYtDlp);
      end;

      if FileExists(TmpZip) then
      begin
        PsCmd :=
          '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' +
          'Add-Type -AssemblyName System.IO.Compression.FileSystem; ' +
          '$z = [System.IO.Compression.ZipFile]::OpenRead(''' + TmpZip + '''); ' +
          'try { foreach ($e in $z.Entries) { ' +
          'if ($e.FullName -match ''(^|/)bin/(ffmpeg|ffprobe)\.exe$'') { ' +
          '$dst = Join-Path ''' + ToolsDir + ''' $e.Name; ' +
          '[System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dst, $true) ' +
          '} } } finally { $z.Dispose() }"';
        if (not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
            PsCmd, '', SW_HIDE, ewWaitUntilTerminated, ResultCode)) or (ResultCode <> 0) then
        begin
          SuppressibleMsgBox(
            ExpandConstant('{cm:VideoToolsDownloadFailed}'),
            mbInformation,
            MB_OK,
            IDOK
          );
        end;
        DeleteFile(TmpZip);
      end;
    end;
  end;
end;

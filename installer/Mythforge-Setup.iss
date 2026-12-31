; Mythforge-Setup.iss: the one file a friend downloads.
;
;   pwsh scripts/verify.ps1          (makes dist\Mythforge.exe)
;   iscc installer\Mythforge-Setup.iss   → installer\Output\Mythforge-Setup.exe
;
; It carries the game itself. Everything else, 20 GB of it, the game fetches behind one bar
; (godot/autoload/kit.gd), because a download that size has to survive a broken line and a
; closed lid, and nothing in Inno Setup's notes says its own downloads do.

#define AppVer "1.2.0"
#define Dist "..\dist"

[Setup]
AppName=Mythforge
AppVersion={#AppVer}
AppPublisher=Mythforge
DefaultDirName={localappdata}\Mythforge
DefaultGroupName=Mythforge
; Per-user, so no admin prompt and a folder the game may write in: it needs both.
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; curl.exe, which does the fetching, came with this Windows 10.
MinVersion=10.0.17134
; What the game will fetch, and the worlds unpacked, so Setup asks for the room first.
ExtraDiskSpaceRequired=23700000000
InfoBeforeFile=before.txt
OutputDir=Output
OutputBaseFilename=Mythforge-Setup
; The game is mostly music and pictures, squeezed already.
Compression=lzma2/fast
SolidCompression=no
WizardStyle=modern
SetupIconFile=..\godot\icon.ico
UninstallDisplayIcon={app}\Mythforge.exe

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[InstallDelete]
; What the installer before this one left: its scripts opened console windows, and its
; launcher looked for the game in the wrong folder.
Type: files; Name: "{app}\installer\bootstrap.ps1"
Type: files; Name: "{app}\installer\mythforge.ps1"
Type: files; Name: "{app}\scripts\install.ps1"

[Files]
Source: "{#Dist}\Mythforge.exe"; DestDir: "{app}"; Flags: ignoreversion
; The storyteller's runtime. Without it beside the exe there is no storyteller at all.
Source: "{#Dist}\libnobodywho-godot-x86_64-pc-windows-msvc-release.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\scripts\start-image-sdcpp.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "..\godot\icon.ico"; DestDir: "{app}"
Source: "..\LICENSE"; DestDir: "{app}"
Source: "..\NOTICE"; DestDir: "{app}"
Source: "..\ACKNOWLEDGMENTS.md"; DestDir: "{app}"
Source: "..\licenses\*"; DestDir: "{app}\licenses"
; Microsoft's own runtime, which all three engines need and a new PC may not have. 19 MB,
; from Microsoft, and only when it is missing or too old. "vc14" is their newest; "vs/17"
; stops at 14.44, and the storyteller needs 14.51.
Source: "https://aka.ms/vc14/vc_redist.x64.exe"; DestDir: "{tmp}"; DestName: "vc_redist.x64.exe"; \
  ExternalSize: 18863152; Flags: external download ignoreversion deleteafterinstall; Check: NeedsRuntime

[Icons]
Name: "{group}\Mythforge"; Filename: "{app}\Mythforge.exe"; WorkingDir: "{app}"; IconFilename: "{app}\icon.ico"
Name: "{autodesktop}\Mythforge"; Filename: "{app}\Mythforge.exe"; WorkingDir: "{app}"; IconFilename: "{app}\icon.ico"; Tasks: desktopicon
Name: "{group}\Uninstall Mythforge"; Filename: "{uninstallexe}"

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /passive /norestart"; Verb: runas; \
  Flags: shellexec waituntilterminated; StatusMsg: "Installing Microsoft's runtime (Windows will ask you)..."; Check: NeedsRuntime
Filename: "{app}\Mythforge.exe"; WorkingDir: "{app}"; Description: "Play Mythforge"; Flags: postinstall nowait skipifsilent

[UninstallDelete]
; What the game fetched into its own folder; Inno only removes what it put there itself.
Type: filesandordirs; Name: "{app}\baked"
Type: filesandordirs; Name: "{app}\stable-diffusion.cpp"
Type: filesandordirs; Name: "{app}\trellis"
Type: files;          Name: "{app}\launcher.log"

[Code]
{ Microsoft's rule: at least as new as the tools the program was built with, and NobodyWho is
  built with 14.51 (read it from the DLL's header when that is updated). Ask the registry, not
  System32: Setup is a 32-bit program and is shown the 32-bit folder, where vcruntime140_1
  never exists. }
function NeedsRuntime: Boolean;
var
  Minor: Cardinal;
begin
  Result := not RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Minor', Minor) or (Minor < 51);
end;

{ The storyteller lives with the saves, and 5 GB is a rude thing to leave behind. The tales
  themselves are never touched. A silent uninstall asks nothing and leaves both. }
procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Models: String;
begin
  Models := ExpandConstant('{userappdata}\Godot\app_userdata\Mythforge\models\');
  if (Step = usPostUninstall) and not UninstallSilent and FileExists(Models + 'Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf') then
    if MsgBox('Remove the storyteller as well (5 GB)? Your heroes, worlds and tales stay either way.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
    begin
      DeleteFile(Models + 'Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf');
      DeleteFile(Models + 'nomic-embed-text-v1.5.Q4_K_M.gguf');
      DeleteFile(Models + 'ggml-base.en.bin');
    end;
end;

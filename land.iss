; مثبّت ويندوز (Inno Setup). يُبنى من GitHub Actions.
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
; لا تغيّر AppId: به يتعرف المثبّت على النسخة القديمة فيُحدّثها
AppId={{7B1E4C52-9A3D-4F6B-8C2E-5D91A0F3B764}
AppName=مخطط الأراضي
AppVersion={#AppVersion}
DefaultDirName={autopf}\LandMap
DisableProgramGroupPage=yes
; تثبيت للمستخدم الحالي دون صلاحية المسؤول
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..
OutputBaseFilename=Land-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\land_native.exe
CloseApplications=yes

[Languages]
#if FileExists(CompilerPath + "Languages\Arabic.isl")
Name: "ar"; MessagesFile: "compiler:Languages\Arabic.isl"
#endif
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\مخطط الأراضي"; Filename: "{app}\land_native.exe"
Name: "{autodesktop}\مخطط الأراضي"; Filename: "{app}\land_native.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\land_native.exe"; Description: "{cm:LaunchProgram,مخطط الأراضي}"; Flags: nowait postinstall skipifsilent

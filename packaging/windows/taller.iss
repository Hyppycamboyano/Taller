#ifndef AppVersion
  #define AppVersion "0.6.2"
#endif
#ifndef StageDir
  #define StageDir "..\..\dist\Taller-0.6.2-windows"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif

[Setup]
AppId={{7B2F5C1E-6D0A-4A8B-9E75-3D1C5B0A2E44}
AppName=Taller
AppVersion={#AppVersion}
AppVerName=Taller {#AppVersion}
AppPublisher=Hyppycamboyano
AppPublisherURL=https://github.com/Hyppycamboyano/Taller
AppSupportURL=https://github.com/Hyppycamboyano/Taller/issues
AppUpdatesURL=https://github.com/Hyppycamboyano/Taller/releases
DefaultDirName={autopf}\Taller
DefaultGroupName=Taller
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename=Taller-{#AppVersion}-setup
SetupIconFile=..\..\share\taller.ico
UninstallDisplayIcon={app}\taller.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Taller"; Filename: "{app}\taller.exe"
Name: "{autodesktop}\Taller"; Filename: "{app}\taller.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\taller.exe"; Description: "{cm:LaunchProgram,Taller}"; Flags: nowait postinstall skipifsilent

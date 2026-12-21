; Windows installer for the Idiot Suite Companion (Inno Setup 6).
; Built by the GitHub workflow, or by build.bat when Inno Setup is installed:
;   ISCC.exe /DAppVersion=0.2.0 installer\IdiotSuiteCompanion.iss
; Installs for the current user only (no admin prompt), next to your other per-user programs.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{7C1E2B54-6A0F-4E8B-9D2B-1D5A3F0C9E11}
AppName=Idiot Suite Companion
AppVersion={#AppVersion}
AppVerName=Idiot Suite Companion {#AppVersion}
AppPublisher=Ed Walker
AppPublisherURL=https://github.com/RealMaeel/IdiotSuiteCompanion
DefaultDirName={localappdata}\Programs\Idiot Suite Companion
DefaultGroupName=Idiot Suite Companion
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=IdiotSuiteCompanion-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\IdiotSuiteCompanion.exe
; the running app holds this mutex, so Setup and the uninstaller ask you to close it first
AppMutex=IdiotSuiteCompanion
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"; Flags: unchecked

[InstallDelete]
; clear the old version's program files first (your settings and data live elsewhere, in %LOCALAPPDATA%\IdiotSuiteCompanion)
Type: filesandordirs; Name: "{app}\_internal"

[Files]
Source: "..\dist\IdiotSuiteCompanion\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Idiot Suite Companion"; Filename: "{app}\IdiotSuiteCompanion.exe"
Name: "{group}\Uninstall Idiot Suite Companion"; Filename: "{uninstallexe}"
Name: "{userdesktop}\Idiot Suite Companion"; Filename: "{app}\IdiotSuiteCompanion.exe"; Tasks: desktopicon

[Registry]
; "Start with Windows" is a setting in the app; uninstalling removes it
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "IdiotSuiteCompanion"; Flags: uninsdeletevalue dontcreatekey

[Run]
; also runs after a silent update from the app ("Update now"), so the companion starts again
Filename: "{app}\IdiotSuiteCompanion.exe"; Description: "Start Idiot Suite Companion"; Flags: nowait postinstall

; Uninstalling leaves your WoW addons and the companion's data folder alone.

; Crea "Instalar-Zoe.exe" con Inno Setup (gratis: jrsoftware.org/isinfo.php).
; Abre este archivo con Inno Setup y pulsa Compilar, o usa el flujo de GitHub incluido.
#define MyAppName "Zoe"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "Joe Johan Santa Cruz"

[Setup]
AppId={{6B7C2E3A-5F0D-4B8E-9A21-0C5D7E1F4A90}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Programs\Zoe
DefaultGroupName=Zoe
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
OutputDir=salida
OutputBaseFilename=Instalar-Zoe
SetupIconFile=..\Zoe Avanzada\programa\zoe.ico
UninstallDisplayIcon={app}\programa\zoe.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=no

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear un icono en el escritorio"
Name: "fondo"; Description: "Avisar mis alarmas aunque cierre la ventana de Zoe (icono junto al reloj, inicia con Windows)"

[Files]
Source: "..\Zoe Avanzada\programa\*"; DestDir: "{app}\programa"; Flags: ignoreversion recursesubdirs
Source: "..\Zoe Avanzada\Abrir-Zoe.vbs"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autodesktop}\Zoe"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\Abrir-Zoe.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\programa\zoe.ico"; Tasks: desktopicon
Name: "{autoprograms}\Zoe"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\Abrir-Zoe.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\programa\zoe.ico"
Name: "{userstartup}\Zoe en segundo plano"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\programa\Zoe-Fondo.vbs"""; WorkingDir: "{app}\programa"; IconFilename: "{app}\programa\zoe.ico"; Tasks: fondo

[Run]
Filename: "{sys}\wscript.exe"; Parameters: """{app}\Abrir-Zoe.vbs"""; Description: "Abrir Zoe ahora"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{sys}\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""Get-CimInstance Win32_Process | Where-Object {{ $_.CommandLine -like '*Zoe-Fondo.ps1*' }} | ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }}"""; Flags: runhidden; RunOnceId: "ParaFondo"

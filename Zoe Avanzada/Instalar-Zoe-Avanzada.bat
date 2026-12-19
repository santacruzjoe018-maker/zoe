@echo off
rem Instala Zoe Avanzada como aplicacion: la copia a tu usuario y crea los iconos.
setlocal
set "SRC=%~dp0"
set "DEST=%LOCALAPPDATA%\Programs\Zoe Avanzada"
echo.
echo Instalando Zoe Avanzada...
if not exist "%SRC%programa\Zoe.ps1" (
  echo.
  echo No encuentro la carpeta "programa". Extrae TODO el zip y vuelve a abrir este archivo.
  echo.
  pause
  exit /b 1
)
if not exist "%DEST%\programa" mkdir "%DEST%\programa"
copy /y "%SRC%programa\*" "%DEST%\programa\" >nul
copy /y "%SRC%Abrir-Zoe.vbs" "%DEST%\" >nul
copy /y "%SRC%Desinstalar-Zoe-Avanzada.bat" "%DEST%\" >nul 2>nul
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d='%DEST%'; $w=New-Object -ComObject WScript.Shell; foreach($f in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))){ $s=$w.CreateShortcut($f+'\Zoe Avanzada.lnk'); $s.TargetPath='wscript.exe'; $s.Arguments='\"'+$d+'\Abrir-Zoe.vbs\"'; $s.WorkingDirectory=$d; $s.IconLocation=$d+'\programa\zoe.ico'; $s.Description='Zoe Avanzada'; $s.Save() }"
echo.
choice /c SN /m "Quieres que Zoe te avise tus alarmas aunque cierres su ventana y que inicie con Windows (S/N)"
if errorlevel 2 goto sinfondo
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d='%DEST%\programa'; $w=New-Object -ComObject WScript.Shell; $s=$w.CreateShortcut([Environment]::GetFolderPath('Startup')+'\Zoe en segundo plano.lnk'); $s.TargetPath='wscript.exe'; $s.Arguments='\"'+$d+'\Zoe-Fondo.vbs\"'; $s.WorkingDirectory=$d; $s.IconLocation=$d+'\zoe.ico'; $s.Save()"
start "" wscript.exe "%DEST%\programa\Zoe-Fondo.vbs"
echo Listo: Zoe avisara en segundo plano y arrancara con Windows.
:sinfondo
echo.
echo Listo. Zoe Avanzada quedo instalada.
echo Tienes su icono en el escritorio y en el menu Inicio.
echo Ya puedes borrar esta carpeta descargada.
echo.
pause

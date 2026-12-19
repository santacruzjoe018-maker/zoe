@echo off
rem Quita Zoe Avanzada: sus iconos y su carpeta. No borra tu biblioteca ni tus ajustes.
setlocal
set "DEST=%LOCALAPPDATA%\Programs\Zoe Avanzada"
powershell -NoProfile -ExecutionPolicy Bypass -Command "foreach($f in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))){ Remove-Item -LiteralPath ($f+'\Zoe Avanzada.lnk') -ErrorAction SilentlyContinue }"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*Zoe-Fondo.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; Remove-Item -LiteralPath ([Environment]::GetFolderPath('Startup')+'\Zoe en segundo plano.lnk') -ErrorAction SilentlyContinue"
if exist "%DEST%" rmdir /s /q "%DEST%"
echo.
echo Zoe Avanzada fue desinstalada.
echo.
pause

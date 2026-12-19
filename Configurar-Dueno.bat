@echo off
rem Pone en Zoe la direccion de TU servidor y TU ID de Google, para que la gente solo inicie sesion con Google.
setlocal
echo.
set /p SRV=Direccion de tu servidor (ej. https://zoe-servidor.tunombre.workers.dev): 
set /p GID=ID de cliente de Google (termina en .apps.googleusercontent.com): 
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f='%~dp0Zoe Avanzada\programa\Zoe.html'; $t=[IO.File]::ReadAllText($f); $a='const BUILD = { server: '''', gid: '''' };'; if(-not $t.Contains($a)){ Write-Host 'Ya estaba configurado o no encontre la linea.'; exit 1 }; $t=$t.Replace($a,'const BUILD = { server: ''%SRV%'', gid: ''%GID%'' };'); [IO.File]::WriteAllText($f,$t,(New-Object Text.UTF8Encoding($false)))"
if errorlevel 1 (echo No se pudo configurar.) else (echo Listo: Zoe ahora usa tu servidor.)
echo.
pause

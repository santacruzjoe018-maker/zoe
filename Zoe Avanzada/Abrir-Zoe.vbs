' Abre a Zoe sin mostrar ventanas negras y deja el aviso en segundo plano (icono junto al reloj).
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
carpeta = fso.GetParentFolderName(WScript.ScriptFullName)
If fso.FileExists(carpeta & "\programa\Zoe-Fondo.vbs") Then
  sh.Run "wscript.exe """ & carpeta & "\programa\Zoe-Fondo.vbs""", 0, False
End If
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & carpeta & "\programa\Zoe.ps1""", 0, False

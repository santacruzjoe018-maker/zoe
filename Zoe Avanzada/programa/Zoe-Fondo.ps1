# Zoe en segundo plano: un iconito junto al reloj que avisa tus alarmas, eventos y recordatorios
# aunque hayas cerrado la ventana de Zoe. No usa internet y no instala nada.
$ErrorActionPreference = 'Stop'
$script:here = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:root = Split-Path -Parent $script:here
$script:dataDir = Join-Path $env:LOCALAPPDATA 'Zoe'
New-Item -ItemType Directory -Force -Path $script:dataDir | Out-Null
$script:agendaFile = Join-Path $script:dataDir 'agenda.json'
$script:vivoFile = Join-Path $script:dataDir 'vivo.txt'
$script:logFile = Join-Path $script:dataDir 'zoe.log'
$script:lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Zoe en segundo plano.lnk'

$created = $false
$script:mutex = New-Object System.Threading.Mutex($true, 'Zoe-Fondo-Una-Sola-Vez', [ref]$created)
if (-not $created) { exit }

try {
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing

  function Open-Zoe {
    $vbs = Join-Path $script:root 'Abrir-Zoe.vbs'
    if (Test-Path $vbs) { Start-Process -FilePath 'wscript.exe' -ArgumentList ('"' + $vbs + '"') }
  }

  function Window-Open {
    try {
      if (-not (Test-Path $script:vivoFile)) { return $false }
      $t = [int64]([IO.File]::ReadAllText($script:vivoFile).Trim())
      $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
      return (($now - $t) -lt 20000)
    } catch { return $false }
  }

  function Startup-On { return (Test-Path $script:lnk) }

  function Set-Startup([bool]$on) {
    if ($on) {
      $vbs = Join-Path $script:here 'Zoe-Fondo.vbs'
      $w = New-Object -ComObject WScript.Shell
      $s = $w.CreateShortcut($script:lnk)
      $s.TargetPath = 'wscript.exe'
      $s.Arguments = '"' + $vbs + '"'
      $s.WorkingDirectory = $script:here
      $s.IconLocation = (Join-Path $script:here 'zoe.ico')
      $s.Save()
    } else {
      Remove-Item -LiteralPath $script:lnk -ErrorAction SilentlyContinue
    }
  }

  $icon = New-Object System.Windows.Forms.NotifyIcon
  $ico = Join-Path $script:here 'zoe.ico'
  if (Test-Path $ico) { $icon.Icon = New-Object System.Drawing.Icon($ico) } else { $icon.Icon = [System.Drawing.SystemIcons]::Information }
  $icon.Text = 'Zoe - avisos activos'
  $menu = New-Object System.Windows.Forms.ContextMenuStrip
  $miOpen = New-Object System.Windows.Forms.ToolStripMenuItem('Abrir Zoe')
  $miStart = New-Object System.Windows.Forms.ToolStripMenuItem('Iniciar con Windows')
  $miStart.Checked = (Startup-On)
  $miExit = New-Object System.Windows.Forms.ToolStripMenuItem('Salir (dejar de avisar)')
  [void]$menu.Items.Add($miOpen)
  [void]$menu.Items.Add($miStart)
  [void]$menu.Items.Add($miExit)
  $icon.ContextMenuStrip = $menu
  $miOpen.add_Click({ Open-Zoe })
  $miStart.add_Click({ Set-Startup (-not (Startup-On)); $miStart.Checked = (Startup-On) })
  $miExit.add_Click({ $icon.Visible = $false; [System.Windows.Forms.Application]::Exit() })
  $icon.add_DoubleClick({ Open-Zoe })
  $icon.add_BalloonTipClicked({ Open-Zoe })
  $icon.Visible = $true

  function Fire([string]$title) {
    try {
      $icon.BalloonTipTitle = 'Zoe'
      $icon.BalloonTipText = $title
      $icon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
      $icon.ShowBalloonTip(15000)
      1..3 | ForEach-Object { [System.Media.SystemSounds]::Exclamation.Play(); Start-Sleep -Milliseconds 700 }
    } catch { Add-Content -Path $script:logFile -Value ('fondo aviso: ' + $_.Exception.Message) }
  }

  function Check-Agenda {
    try {
      if (-not (Test-Path $script:agendaFile)) { return }
      if (Window-Open) { return }
      $raw = [IO.File]::ReadAllText($script:agendaFile)
      if (-not $raw.Trim()) { return }
      $items = @(ConvertFrom-Json $raw)
      if ($items.Count -eq 0) { return }
      $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
      $changed = $false
      foreach ($it in $items) {
        if ($it.done -or $it.fired -or $it.type -eq 'tarea') { continue }
        $at = [double]$it.at
        if ($at -le 0 -or $at -gt $now) { continue }
        $it.fired = $true
        $changed = $true
        if (($now - $at) -gt 3600000) { continue }
        $name = if ($it.type -eq 'alarma') { 'Alarma' } elseif ($it.type -eq 'evento') { 'Evento' } else { 'Recordatorio' }
        Add-Member -InputObject $it -NotePropertyName bg -NotePropertyValue $true -Force
        if ($it.rep -eq 'd') { $it.at = $at + 86400000; $it.fired = $false }
        Fire ($name + ': ' + [string]$it.title)
      }
      if ($changed) {
        $json = ConvertTo-Json -InputObject @($items) -Depth 5 -Compress
        [IO.File]::WriteAllText($script:agendaFile, $json, (New-Object Text.UTF8Encoding($false)))
      }
    } catch { Add-Content -Path $script:logFile -Value ('fondo: ' + $_.Exception.Message) }
  }

  $timer = New-Object System.Windows.Forms.Timer
  $timer.Interval = 5000
  $timer.add_Tick({ Check-Agenda })
  $timer.Start()
  [System.Windows.Forms.Application]::Run()
  $timer.Stop()
  $icon.Dispose()
} catch {
  Add-Content -Path $script:logFile -Value ('fondo error: ' + $_.Exception.Message)
} finally {
  try { $script:mutex.ReleaseMutex() } catch {}
}

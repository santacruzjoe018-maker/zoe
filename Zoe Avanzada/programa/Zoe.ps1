# Zoe - lanzador para Windows
# Abre la ventana de Zoe y le permite abrir las aplicaciones que le pidas.
# No instala nada. Solo escucha en tu propia computadora (127.0.0.1).

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataDir = Join-Path $env:LOCALAPPDATA 'Zoe'
New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
$logFile = Join-Path $dataDir 'zoe.log'

function Show-Error([string]$text) {
  try {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show($text, 'Zoe') | Out-Null
  } catch {}
}

function Get-Bytes([string]$s) { return [Text.Encoding]::UTF8.GetBytes($s) }

function Send-Response($res, [int]$code, [string]$type, [byte[]]$bytes) {
  $res.StatusCode = $code
  $res.ContentType = $type
  $res.AddHeader('Cache-Control', 'no-store')
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
  $res.OutputStream.Close()
}

function Normalize-Name([string]$s) {
  $d = $s.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($c in $d.ToCharArray()) {
    if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
  }
  $r = $sb.ToString() -replace '[^a-z0-9 ]', ' '
  $r = ($r -replace '\s+', ' ').Trim()
  $r = $r -replace '^(?:(?:el|la|los|las|mi|app|aplicacion|programa|de)\s+)+', ''
  return $r
}

# Herramientas de Windows y programas comunes (nombre normalizado -> comando)
$tools = @{
  'calculadora' = 'calc.exe'
  'calculator' = 'calc.exe'
  'bloc de notas' = 'notepad.exe'
  'notepad' = 'notepad.exe'
  'paint' = 'mspaint.exe'
  'explorador' = 'explorer.exe'
  'explorador de archivos' = 'explorer.exe'
  'archivos' = 'explorer.exe'
  'configuracion' = 'ms-settings:'
  'ajustes' = 'ms-settings:'
  'administrador de tareas' = 'taskmgr.exe'
  'simbolo del sistema' = 'cmd.exe'
  'cmd' = 'cmd.exe'
  'panel de control' = 'control.exe'
  'herramienta de recortes' = 'snippingtool.exe'
  'recortes' = 'snippingtool.exe'
  'camara' = 'microsoft.windows.camera:'
  'word' = 'winword.exe'
  'excel' = 'excel.exe'
  'powerpoint' = 'powerpnt.exe'
  'outlook' = 'outlook.exe'
  'chrome' = 'chrome.exe'
  'google chrome' = 'chrome.exe'
  'edge' = 'msedge.exe'
  'microsoft edge' = 'msedge.exe'
  'firefox' = 'firefox.exe'
}

# Sitios web
$sites = @{
  'youtube' = 'https://www.youtube.com'
  'gmail' = 'https://mail.google.com'
  'correo' = 'https://mail.google.com'
  'google' = 'https://www.google.com'
  'maps' = 'https://maps.google.com'
  'mapas' = 'https://maps.google.com'
  'drive' = 'https://drive.google.com'
  'calendario' = 'https://calendar.google.com'
  'traductor' = 'https://translate.google.com'
  'noticias' = 'https://news.google.com'
  'facebook' = 'https://www.facebook.com'
  'instagram' = 'https://www.instagram.com'
  'tiktok' = 'https://www.tiktok.com'
  'twitter' = 'https://x.com'
  'claude' = 'https://claude.ai'
}

# Si el programa no esta instalado, se abre su version web
$webFallback = @{
  'spotify' = 'https://open.spotify.com'
  'whatsapp' = 'https://web.whatsapp.com'
  'netflix' = 'https://www.netflix.com'
  'telegram' = 'https://web.telegram.org'
  'discord' = 'https://discord.com/app'
}

$script:appIndex = $null
$script:preload = $false
function Get-AppIndex {
  if ($null -eq $script:appIndex) {
    $script:appIndex = @(Get-StartApps | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Id = $_.AppID; N = (Normalize-Name $_.Name) } })
  }
  return $script:appIndex
}

function Open-Something([string]$name) {
  $n = Normalize-Name $name
  if ($n.Length -lt 2) { return $false }

  if ($sites.ContainsKey($n)) {
    Start-Process $sites[$n]
    return $true
  }
  if ($tools.ContainsKey($n)) {
    try { Start-Process $tools[$n]; return $true } catch {}
  }
  # Cualquier aplicacion instalada que aparezca en el menu Inicio
  if ($n.Length -ge 3) {
    try {
      $idx = Get-AppIndex
      $hit = $idx | Where-Object { $_.N -eq $n } | Select-Object -First 1
      if (-not $hit) { $hit = $idx | Where-Object { $_.N.StartsWith($n) } | Sort-Object { $_.Name.Length } | Select-Object -First 1 }
      if (-not $hit) { $hit = $idx | Where-Object { $_.N.Contains($n) } | Sort-Object { $_.Name.Length } | Select-Object -First 1 }
      if ($hit) {
        Start-Process ('shell:AppsFolder\' + $hit.Id)
        return $true
      }
    } catch {}
  }
  if ($webFallback.ContainsKey($n)) {
    Start-Process $webFallback[$n]
    return $true
  }
  return $false
}

# Estadisticas del equipo: RAM, procesador, temperatura, GPU y disco (se guardan 2 segundos para no cargar el equipo)
$script:statCache = $null
$script:statAt = [datetime]::MinValue
$script:smiPath = $null
function Get-Stats {
  if ($script:statCache -and (((Get-Date) - $script:statAt).TotalSeconds -lt 2)) { return $script:statCache }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $ramTotal = 0.0; $ramUsed = 0.0; $cpu = -1; $temp = -1; $tsrc = 'none'; $gpu = -1; $disk = -1
  try {
    $os = Get-CimInstance Win32_OperatingSystem
    $ramTotal = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $ramUsed = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 1)
  } catch {}
  try {
    $c = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
    if ($c) { $cpu = [int]$c.PercentProcessorTime }
  } catch {}
  if ($cpu -lt 0) {
    try { $cpu = [int](Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average } catch {}
  }
  try {
    $d = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
    if ($d) { $disk = [math]::Min(100, [int]$d.PercentDiskTime) }
  } catch {}
  # 1) Temperatura real del procesador si LibreHardwareMonitor u OpenHardwareMonitor estan abiertos
  foreach ($ns in @('root/LibreHardwareMonitor', 'root/OpenHardwareMonitor')) {
    if ($temp -gt 0) { break }
    try {
      $sens = @(Get-CimInstance -Namespace $ns -ClassName Sensor -Filter "SensorType='Temperature'" -ErrorAction Stop)
      if ($sens.Count -gt 0) {
        $cs = @($sens | Where-Object { $_.Name -match 'CPU|Core|Package|Tctl|Tdie' })
        if ($cs.Count -eq 0) { $cs = $sens }
        $mx = ($cs | Measure-Object -Property Value -Maximum).Maximum
        if ($mx -gt 0 -and $mx -lt 130) { $temp = [math]::Round([double]$mx, 0); $tsrc = 'hw' }
      }
    } catch {}
  }
  # 2) Zona termica de Windows (en muchos equipos es un valor fijo)
  if ($temp -le 0) {
    try {
      $vals = @()
      foreach ($z in @(Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction Stop)) {
        if ($z.HighPrecisionTemperature) { $vals += ([double]$z.HighPrecisionTemperature / 10 - 273.15) }
        elseif ($z.Temperature) { $vals += ([double]$z.Temperature - 273.15) }
      }
      $vals = @($vals | Where-Object { $_ -gt 0 -and $_ -lt 130 })
      if ($vals.Count -gt 0) { $temp = [math]::Round(($vals | Measure-Object -Maximum).Maximum, 0); $tsrc = 'acpi' }
    } catch {}
  }
  if ($temp -le 0) {
    try {
      $vals = @()
      foreach ($z in @(Get-CimInstance -Namespace 'root/wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)) { $vals += ([double]$z.CurrentTemperature / 10 - 273.15) }
      $vals = @($vals | Where-Object { $_ -gt 0 -and $_ -lt 130 })
      if ($vals.Count -gt 0) { $temp = [math]::Round(($vals | Measure-Object -Maximum).Maximum, 0); $tsrc = 'acpi' }
    } catch {}
  }
  # 3) Temperatura de la tarjeta grafica NVIDIA (si existe nvidia-smi)
  if ($null -eq $script:smiPath) {
    $script:smiPath = ''
    foreach ($cand in @((Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'), (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'))) {
      if (Test-Path $cand) { $script:smiPath = $cand; break }
    }
  }
  if ($script:smiPath) {
    try {
      $o = & $script:smiPath --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1
      $g = 0; if ([int]::TryParse(([string]$o).Trim(), [ref]$g) -and $g -gt 0 -and $g -lt 130) { $gpu = $g }
    } catch {}
  }
  $json = '{"ramTotal":' + $ramTotal.ToString($inv) + ',"ramUsed":' + $ramUsed.ToString($inv) + ',"cpu":' + ([double]$cpu).ToString($inv) + ',"temp":' + ([double]$temp).ToString($inv) + ',"tsrc":"' + $tsrc + '","gpu":' + ([double]$gpu).ToString($inv) + ',"disk":' + ([double]$disk).ToString($inv) + '}'
  $script:statCache = $json
  $script:statAt = Get-Date
  return $json
}

# Modo estudio: brillo, navegador, Word y juegos abiertos
$script:origBright = $null
$script:lastGames = @{}
$brightFile = Join-Path $dataDir 'brillo.txt'

function Get-Bright {
  try { return [int](Get-CimInstance -Namespace 'root/wmi' -ClassName WmiMonitorBrightness -ErrorAction Stop | Select-Object -First 1).CurrentBrightness } catch { return $null }
}
function Set-Bright([int]$v) {
  try {
    $m = Get-CimInstance -Namespace 'root/wmi' -ClassName WmiMonitorBrightnessMethods -ErrorAction Stop | Select-Object -First 1
    Invoke-CimMethod -InputObject $m -MethodName WmiSetBrightness -Arguments @{ Timeout = [uint32]1; Brightness = [byte]$v } -ErrorAction Stop | Out-Null
    return $true
  } catch { return $false }
}
function Restore-Bright {
  if ($null -ne $script:origBright) { [void](Set-Bright $script:origBright); $script:origBright = $null }
  try { if (Test-Path $brightFile) { Remove-Item $brightFile -Force } } catch {}
}

$gameProcs = @('minecraft','minecraftlauncher','fortniteclient-win64-shipping','valorant-win64-shipping','valorant','leagueoflegends','league of legends','roblox','robloxplayerbeta','robloxplayerlauncher','genshinimpact','yuanshen','gta5','gtav','cs2','csgo','dota2','r5apex','overwatch','modernwarfare','cod','fc24','fc25','fc26','fifa23','fifa22','rocketleague','among us','terraria','stardew valley','eldenring','tslgame','brawlhalla','freefire','hearthstone','wow','diablo iv','apex','rainbowsix','siege','payday2','payday3','amongus','fallguys_client','fallguys_client_game','palworld-win64-shipping','hollow knight','celeste','undertale','osu!')
$gameTitle = 'roblox|minecraft|fortnite|valorant|league of legends|genshin|free fire|poki|friv|y8\.com|miniclip|crazygames|itch\.io|kongregate|armor ?games|addicting ?games|juegos|jugar|\bgames?\b|slither|agar\.io|krunker'

function Get-OpenGames {
  $out = @()
  $script:lastGames = @{}
  try {
    if (-not ('ZWin' -as [type])) {
      Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public class ZWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  public static List<object[]> List() {
    var r = new List<object[]>();
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h)) return true;
      var sb = new StringBuilder(256); GetWindowText(h, sb, 256);
      if (sb.Length == 0) return true;
      uint pid; GetWindowThreadProcessId(h, out pid);
      r.Add(new object[] { h.ToInt64(), (int)pid, sb.ToString() });
      return true;
    }, IntPtr.Zero);
    return r;
  }
}
"@
    }
    $browsers = @('msedge','chrome','firefox','brave','opera','vivaldi')
    foreach ($w in [ZWin]::List()) {
      $hwnd = [int64]$w[0]; $procId = [int]$w[1]; $title = [string]$w[2]
      if ($procId -eq $PID -or $title -match 'Zoe') { continue }
      $pn = ''
      try { $pn = (Get-Process -Id $procId -ErrorAction Stop).ProcessName.ToLowerInvariant() } catch { continue }
      $isBrowser = $browsers -contains $pn
      $hit = $false
      if ($isBrowser) { $hit = ($title -match $gameTitle) }
      elseif ($pn -eq 'javaw') { $hit = ($title -match 'minecraft') }
      else { $hit = ($gameProcs -contains $pn) }
      if ($hit) {
        $script:lastGames[[string]$hwnd] = $procId
        $out += [pscustomobject]@{ id = [string]$hwnd; name = $pn; title = $title; web = $isBrowser }
      }
    }
  } catch { Add-Content -Path $logFile -Value ("juegos: " + $_.Exception.Message) }
  return $out
}

function Close-Games([string]$ids) {
  $n = 0
  foreach ($id in ($ids -split ',')) {
    $id = $id.Trim()
    if ($id -and $script:lastGames.ContainsKey($id)) {
      try { [void][ZWin]::PostMessage([IntPtr][int64]$id, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); $n++ } catch {}
    }
  }
  return $n
}

function Start-Study($q) {
  $res = [ordered]@{ ok = $true; nav = $false; word = $false; bri = 'off'; games = @() }
  if ($q['nav'] -eq '1') { try { Start-Process 'https://www.google.com'; $res.nav = $true } catch {} }
  if ($q['word'] -eq '1') { try { $res.word = [bool](Open-Something 'word') } catch {} }
  if ($q['bri'] -eq '1') {
    $drop = 20; [void][int]::TryParse([string]$q['drop'], [ref]$drop)
    $drop = [math]::Min(60, [math]::Max(5, $drop))
    $cur = Get-Bright
    if ($null -eq $cur) { $res.bri = 'nosup' }
    else {
      if ($null -eq $script:origBright) { $script:origBright = $cur; try { Set-Content -Path $brightFile -Value $cur } catch {} }
      $new = [math]::Max(10, $script:origBright - $drop)
      $res.bri = if (Set-Bright $new) { 'ok' } else { 'nosup' }
    }
  }
  if ($q['juegos'] -eq '1') { $res.games = @(Get-OpenGames) }
  return $res
}
function Read-Body($req, [int]$max) {
  if ($req.ContentLength64 -gt $max) { throw 'cuerpo muy grande' }
  $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
  $t = $sr.ReadToEnd()
  if ($t.Length -gt $max) { throw 'cuerpo muy grande' }
  return $t
}

# Guarda codigo en Documentos\Zoe Proyectos. Nunca lo ejecuta ni sobreescribe archivos.
function Save-Code($j) {
  $name = ([string]$j.name) -replace '[^A-Za-z0-9._ -]', '_'
  $name = $name.Trim('. ')
  if ($name.Length -eq 0) { $name = 'codigo.txt' }
  if ($name.Length -gt 60) { $name = $name.Substring($name.Length - 60) }
  $ext = [IO.Path]::GetExtension($name).ToLower()
  $okExt = @('.html','.htm','.css','.js','.jsx','.ts','.tsx','.json','.py','.txt','.md','.csv','.java','.c','.cpp','.cs','.go','.rs','.php','.sql','.xml','.yml','.yaml','.kt','.swift','.rb','.lua')
  if ($okExt -notcontains $ext) { $name = $name + '.txt'; $ext = '.txt' }
  if ($name -match '^(con|prn|aux|nul|com\d|lpt\d)(\.|$)') { $name = '_' + $name }
  $dir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Zoe Proyectos'
  [void][IO.Directory]::CreateDirectory($dir)
  $stem = [IO.Path]::GetFileNameWithoutExtension($name)
  $full = Join-Path $dir $name
  $k = 1
  while ((Test-Path -LiteralPath $full) -and $k -lt 500) { $full = Join-Path $dir ($stem + '-' + $k + $ext); $k++ }
  [IO.File]::WriteAllText($full, [string]$j.text, (New-Object Text.UTF8Encoding($false)))
  return $full
}

# Llama a un servicio https que el usuario conecto y confirmo. Bloquea direcciones locales.
function Call-Api($j) {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $uri = $null
  if (-not [Uri]::TryCreate([string]$j.url, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https') { return @{ ok = $false; error = 'solo https' } }
  $hostName = $uri.Host.ToLower()
  if ($hostName -eq 'localhost' -or $hostName.EndsWith('.local') -or $hostName.EndsWith('.internal') -or $hostName.EndsWith('.localhost')) { return @{ ok = $false; error = 'direccion no permitida' } }
  try { $addrs = [Net.Dns]::GetHostAddresses($hostName) } catch { return @{ ok = $false; error = 'no encontre el servidor' } }
  foreach ($ip in $addrs) {
    if ($ip.AddressFamily -eq 'InterNetworkV6') {
      if ($ip.IsIPv6LinkLocal -or $ip.IsIPv6SiteLocal -or [Net.IPAddress]::IsLoopback($ip) -or $ip.ToString() -match '^(fc|fd|::)') { return @{ ok = $false; error = 'direccion no permitida' } }
    } else {
      $b = $ip.GetAddressBytes()
      if ($b[0] -eq 10 -or $b[0] -eq 127 -or $b[0] -eq 0 -or ($b[0] -eq 169 -and $b[1] -eq 254) -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168) -or ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127)) { return @{ ok = $false; error = 'direccion no permitida' } }
    }
  }
  $m = ([string]$j.method).ToUpper()
  if (@('GET','POST','PUT','PATCH','DELETE') -notcontains $m) { $m = 'GET' }
  $hdr = @{}
  if ($j.headers) {
    foreach ($pr in $j.headers.PSObject.Properties) {
      $hn = [string]$pr.Name; $hv = [string]$pr.Value
      if ($hn -match '^[A-Za-z0-9-]{1,40}$' -and $hn -notmatch '^(host|content-length|connection|transfer-encoding)$' -and $hv.Length -le 800 -and $hv -notmatch '[\r\n]') { $hdr[$hn] = $hv }
    }
  }
  $args2 = @{ Uri = $uri.AbsoluteUri; Method = $m; Headers = $hdr; UseBasicParsing = $true; TimeoutSec = 20; MaximumRedirection = 0; ErrorAction = 'Stop' }
  if ($j.body -and $m -ne 'GET') { $args2.Body = [Text.Encoding]::UTF8.GetBytes([string]$j.body); $args2.ContentType = 'application/json; charset=utf-8' }
  $code = 0; $txt = ''
  try {
    $r = Invoke-WebRequest @args2
    $code = [int]$r.StatusCode; $txt = [string]$r.Content
  } catch {
    $ex = $_.Exception
    if ($ex.Response) {
      $code = [int]$ex.Response.StatusCode
      try { $sr2 = New-Object IO.StreamReader($ex.Response.GetResponseStream()); $txt = $sr2.ReadToEnd() } catch {}
    } else { return @{ ok = $false; error = 'no pude conectar' } }
  }
  if ($txt.Length -gt 6000) { $txt = $txt.Substring(0, 6000) + ' ...(recortado)' }
  return @{ ok = $true; status = $code; body = $txt }
}

function To-Json($o) { return (ConvertTo-Json -InputObject $o -Depth 5 -Compress) }

$script:byeAt = $null
$script:lastSeen = Get-Date
$script:lastBeat = [DateTime]::MinValue
$agendaFile = Join-Path $dataDir 'agenda.json'
$vivoFile = Join-Path $dataDir 'vivo.txt'
$script:token = [guid]::NewGuid().ToString('N')

function Handle-Request($ctx) {
  $req = $ctx.Request
  $res = $ctx.Response
  try {
    if ($req.UserHostName -notlike '127.0.0.1:*') {
      Send-Response $res 403 'text/plain' (Get-Bytes 'no')
      return
    }
    $path = $req.Url.AbsolutePath
    $script:lastSeen = Get-Date

    if ($path -eq '/' -or $path -eq '/index.html' -or $path -eq '/Zoe.html') {
      $script:byeAt = $null
      $script:preload = $true
      Send-Response $res 200 'text/html; charset=utf-8' $script:htmlBytes
      return
    }
    if ($path -eq '/favicon.ico') {
      Send-Response $res 404 'text/plain' (Get-Bytes '')
      return
    }
    if ($req.QueryString['t'] -ne $script:token) {
      Send-Response $res 403 'text/plain' (Get-Bytes 'no')
      return
    }
    $script:byeAt = $null
    if ($path -eq '/ping') {
      # Latido: el agente de segundo plano sabe que la ventana de Zoe esta abierta y no duplica los avisos.
      if (((Get-Date) - $script:lastBeat).TotalSeconds -gt 4) {
        $script:lastBeat = Get-Date
        try { [IO.File]::WriteAllText($vivoFile, [string][DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) } catch {}
      }
      Send-Response $res 200 'text/plain' (Get-Bytes 'ok')
    } elseif ($path -eq '/agenda' -and $req.HttpMethod -eq 'POST') {
      $out = '{"ok":false}'
      try {
        $raw = Read-Body $req 300000
        $chk = ConvertFrom-Json $raw
        [IO.File]::WriteAllText($agendaFile, $raw, (New-Object Text.UTF8Encoding($false)))
        $out = '{"ok":true}'
      } catch { Add-Content -Path $logFile -Value ("agenda: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes $out)
    } elseif ($path -eq '/agenda') {
      $out = '[]'
      try { if (Test-Path $agendaFile) { $out = [IO.File]::ReadAllText($agendaFile); if (-not $out.Trim()) { $out = '[]' } } } catch {}
      Send-Response $res 200 'application/json' (Get-Bytes $out)
    } elseif ($path -eq '/bye') {
      $script:byeAt = Get-Date
      Send-Response $res 200 'text/plain' (Get-Bytes 'ok')
    } elseif ($path -eq '/abrir') {
      $ok = $false
      try { $ok = Open-Something ([string]$req.QueryString['n']) } catch { Add-Content -Path $logFile -Value ("abrir: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes ('{"ok":' + $ok.ToString().ToLower() + '}'))
    } elseif ($path -eq '/stats') {
      $js = '{"ramTotal":0,"ramUsed":0,"cpu":-1,"temp":-1}'
      try { $js = Get-Stats } catch { Add-Content -Path $logFile -Value ("stats: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes $js)
    } elseif ($path -eq '/estudio') {
      $js = '{"ok":false}'
      try {
        if ($req.QueryString['on'] -eq '0') { Restore-Bright; $js = '{"ok":true}' }
        else { $r = Start-Study $req.QueryString; $js = To-Json $r }
      } catch { Add-Content -Path $logFile -Value ("estudio: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes $js)
    } elseif ($path -eq '/cerrar') {
      $n = 0
      try { $n = Close-Games ([string]$req.QueryString['ids']) } catch { Add-Content -Path $logFile -Value ("cerrar: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes ('{"ok":true,"n":' + $n + '}'))
    } elseif ($path -eq '/url') {
      $u = ([string]$req.QueryString['n']).Trim()
      $ok = $false
      if ($u -match '^https?://[^\s]+$' -and $u.Length -le 2000) {
        try { Start-Process $u; $ok = $true } catch {}
      }
      Send-Response $res 200 'application/json' (Get-Bytes ('{"ok":' + $ok.ToString().ToLower() + '}'))
    } elseif ($path -eq '/guardar' -and $req.HttpMethod -eq 'POST') {
      $out = '{"ok":false}'
      try { $j = ConvertFrom-Json (Read-Body $req 600000); $full = Save-Code $j; $out = To-Json @{ ok = $true; path = $full } }
      catch { Add-Content -Path $logFile -Value ("guardar: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes $out)
    } elseif ($path -eq '/api' -and $req.HttpMethod -eq 'POST') {
      $out = '{"ok":false,"error":"no se pudo"}'
      try { $j = ConvertFrom-Json (Read-Body $req 20000); $out = To-Json (Call-Api $j) }
      catch { Add-Content -Path $logFile -Value ("api: " + $_.Exception.Message) }
      Send-Response $res 200 'application/json' (Get-Bytes $out)
    } elseif ($path -eq '/buscar') {
      $q = ([string]$req.QueryString['n']).Trim()
      if ($q.Length -gt 200) { $q = $q.Substring(0, 200) }
      $ok = $false
      if ($q.Length -gt 0) {
        try { Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($q)); $ok = $true } catch {}
      }
      Send-Response $res 200 'application/json' (Get-Bytes ('{"ok":' + $ok.ToString().ToLower() + '}'))
    } else {
      Send-Response $res 404 'text/plain' (Get-Bytes 'no')
    }
  } catch {
    Add-Content -Path $logFile -Value ("peticion: " + $_.Exception.Message)
    try { $res.Abort() } catch {}
  }
}

# Si la vez anterior Zoe se cerro con el brillo bajado, lo devuelve
try {
  if (Test-Path $brightFile) {
    $b0 = 0
    if ([int]::TryParse(([IO.File]::ReadAllText($brightFile)).Trim(), [ref]$b0) -and $b0 -gt 0) { [void](Set-Bright $b0) }
    Remove-Item $brightFile -Force
  }
} catch {}

try {
  $htmlPath = Join-Path $here 'Zoe.html'
  if (-not (Test-Path $htmlPath)) {
    throw 'No encuentro Zoe.html junto a Zoe.ps1. Extrae todo el contenido del zip en una misma carpeta.'
  }
  $html = [IO.File]::ReadAllText($htmlPath, [Text.Encoding]::UTF8).Replace('__TOKEN__', $script:token)
  $script:htmlBytes = Get-Bytes $html

  $listener = $null
  $port = 0
  foreach ($p in 48721..48730) {
    $l = New-Object System.Net.HttpListener
    $l.Prefixes.Add("http://127.0.0.1:$p/")
    try { $l.Start(); $listener = $l; $port = $p; break } catch { $l.Close() }
  }
  if (-not $listener) { throw 'No pude iniciar el servidor local de Zoe. Cierra otras ventanas de Zoe e intenta de nuevo.' }

  $url = "http://127.0.0.1:$port/"
  $edge = @(${env:ProgramFiles(x86)}, $env:ProgramFiles) | ForEach-Object { Join-Path $_ 'Microsoft\Edge\Application\msedge.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
  $chrome = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA) | ForEach-Object { Join-Path $_ 'Google\Chrome\Application\chrome.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
  $browser = if ($edge) { $edge } else { $chrome }

  $started = Get-Date
  $proc = $null
  if ($browser) {
    $profileDir = Join-Path $dataDir 'perfil'
    $browserArgs = @("--app=$url", "--user-data-dir=`"$profileDir`"", '--window-size=1000,900', '--no-first-run', '--no-default-browser-check')
    $proc = Start-Process -FilePath $browser -ArgumentList $browserArgs -PassThru
  } else {
    Start-Process $url
  }

  $pending = $listener.BeginGetContext($null, $null)
  while ($true) {
    if ($pending.AsyncWaitHandle.WaitOne(1000)) {
      $ctx = $listener.EndGetContext($pending)
      $pending = $listener.BeginGetContext($null, $null)
      Handle-Request $ctx
      if ($script:preload) {
        $script:preload = $false
        try { [void](Get-AppIndex) } catch {}
      }
    }
    $now = Get-Date
    if ($script:byeAt -and (($now - $script:byeAt).TotalSeconds -gt 4)) { break }
    $alive = $proc -and (-not $proc.HasExited)
    if ($proc -and $proc.HasExited -and (($now - $started).TotalSeconds -gt 8)) { break }
    if (-not $alive -and (($now - $script:lastSeen).TotalSeconds -gt 180)) { break }
  }
  Restore-Bright
  $listener.Stop()
  $listener.Close()
} catch {
  Add-Content -Path $logFile -Value ((Get-Date).ToString('s') + ' ' + $_.Exception.Message)
  Show-Error ('Zoe no pudo iniciar.' + [Environment]::NewLine + $_.Exception.Message)
}

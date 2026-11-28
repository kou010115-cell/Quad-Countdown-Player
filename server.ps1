# Quad-Countdown-Player - local server (Windows PowerShell 5.1+)
# Serves index.html from this folder on localhost and opens it in a Microsoft Edge app window.
# Videos are chosen inside the app and never leave this PC.
# -Hidden: started without a console window (from the .vbs). The server stops by itself when the app window is closed.
param([int]$Port = 8790, [switch]$Hidden)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$sep = [System.IO.Path]::DirectorySeparatorChar
$rootFull = [System.IO.Path]::GetFullPath($root).TrimEnd($sep) + $sep
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$appId = 'quad-timer-player'

# Japanese text is written as \u escapes so this file stays plain ASCII (Windows PowerShell 5.1 reads it as ANSI)
function J([string]$s) { [regex]::Unescape($s) }
function Fail([string]$msg) {
  if ($Hidden) {
    try { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show($msg, 'Quad-Countdown-Player') } catch {}
  } else { Write-Host $msg; Read-Host 'Press Enter to close' }
  exit 1
}

function Send-Bytes($res, [byte[]]$bytes, [string]$type, [int]$status = 200) {
  $res.StatusCode = $status
  $res.ContentType = $type
  $res.Headers.Add('Cache-Control', 'no-store')
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
}
function Send-Text($res, [string]$text, [string]$type = 'text/plain; charset=utf-8', [int]$status = 200) {
  Send-Bytes $res ($utf8NoBom.GetBytes($text)) $type $status
}

function Open-App([string]$u) {
  try {
    $edge = @(${env:ProgramFiles(x86)}, $env:ProgramFiles) | Where-Object { $_ } |
      ForEach-Object { Join-Path $_ 'Microsoft\Edge\Application\msedge.exe' } |
      Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($edge) { Start-Process -FilePath $edge -ArgumentList "--app=$u", '--start-maximized', '--autoplay-policy=no-user-gesture-required' }
    else { Start-Process $u }
  } catch { Write-Host "  Open $u in your browser." }
}

# Is this app already answering on this port?
function Test-Running([int]$p) {
  try {
    $rq = [System.Net.HttpWebRequest]::Create("http://localhost:$p/api/ping")
    $rq.Proxy = $null; $rq.Timeout = 700; $rq.ReadWriteTimeout = 700
    $rs = $rq.GetResponse()
    try { $sr = New-Object System.IO.StreamReader($rs.GetResponseStream()); return ($sr.ReadToEnd() -eq $appId) } finally { $rs.Close() }
  } catch { return $false }
}

$mime = @{
  '.html' = 'text/html; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.css' = 'text/css; charset=utf-8'
  '.json' = 'application/json; charset=utf-8'; '.png' = 'image/png'; '.ico' = 'image/x-icon'; '.svg' = 'image/svg+xml'; '.ttf' = 'font/ttf'
}

# Find a free port (or, when this app is already running, just open another window)
$listener = $null
for ($p = $Port; $p -lt $Port + 20; $p++) {
  $l = New-Object System.Net.HttpListener
  $l.Prefixes.Add("http://localhost:$p/")
  try { $l.Start(); $listener = $l; $Port = $p; break } catch { $l.Close() }
  if (Test-Running $p) { Open-App "http://localhost:$p/"; exit 0 }
}
if (-not $listener) {
  Fail ((J '\u8d77\u52d5\u3067\u304d\u307e\u305b\u3093\u3067\u3057\u305f\u3002\u307b\u304b\u306e\u30a2\u30d7\u30ea\u3092\u9589\u3058\u3066\u304b\u3089\u3001\u3082\u3046\u4e00\u5ea6\u8d77\u52d5\u3057\u3066\u304f\u3060\u3055\u3044\u3002') + "`n(port 8790-8809)")
}

$url = "http://localhost:$Port/"
try { $host.UI.RawUI.WindowTitle = "Quad-Countdown-Player - $url" } catch {}
Write-Host ''
Write-Host "  Quad-Countdown-Player is running:  $url"
Write-Host '  Keep this window open while you use the app. Close it to stop.'
Write-Host '  (It also stops by itself a few seconds after the app window is closed.)'
Write-Host ''

Open-App $url

# Stop by itself when the app is closed: the app pings every 15 s and sends "quit" when its window closes.
$started  = Get-Date
$lastSeen = $null
$quitAt   = $null
$pending  = $null
while ($listener.IsListening) {
  if (-not $pending) { $pending = $listener.BeginGetContext($null, $null) }
  if (-not $pending.AsyncWaitHandle.WaitOne(1000)) {
    $now = Get-Date
    if ($quitAt -and ($now - $quitAt).TotalSeconds -gt 6 -and $lastSeen -le $quitAt) { break }
    if ($lastSeen -and ($now - $lastSeen).TotalSeconds -gt 180) { break }
    if (-not $lastSeen -and ($now - $started).TotalMinutes -gt 10) { break }   # the app never opened
    continue
  }
  try { $ctx = $listener.EndGetContext($pending) } catch { break } finally { $pending = $null }
  $lastSeen = Get-Date
  $req = $ctx.Request
  $res = $ctx.Response
  try {
    $path = [System.Uri]::UnescapeDataString($req.Url.AbsolutePath)
    if ($path -eq '/api/ping') { Send-Text $res $appId }
    elseif ($path -eq '/api/quit') { $quitAt = Get-Date; Send-Text $res 'ok' }
    else {
      if ($path -eq '/' -or $path -eq '') { $path = '/index.html' }
      $rel = $path.TrimStart('/').Replace('/', [string]$sep)
      $file = [System.IO.Path]::GetFullPath((Join-Path $root $rel))
      if (-not $file.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) { Send-Text $res 'forbidden' 'text/plain' 403 }
      elseif (Test-Path -LiteralPath $file -PathType Leaf) {
        $type = $mime[[System.IO.Path]::GetExtension($file).ToLower()]
        if (-not $type) { Send-Text $res 'not found' 'text/plain' 404 }
        else { Send-Bytes $res ([System.IO.File]::ReadAllBytes($file)) $type }
      }
      else { Send-Text $res 'not found' 'text/plain' 404 }
    }
  }
  catch {
    Write-Host ('Error: ' + $_.Exception.Message)
    try { Send-Text $res 'error' 'text/plain' 500 } catch {}
  }
  finally { try { $res.Close() } catch {} }
}
try { $listener.Stop(); $listener.Close() } catch {}

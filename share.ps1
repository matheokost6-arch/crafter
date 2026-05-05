$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$webDir   = $PSScriptRoot
$shareDir = Join-Path $webDir '_share'
$distDir  = Resolve-Path (Join-Path $webDir '..\dist') -ErrorAction SilentlyContinue

Write-Host ''
Write-Host '== Crafter - partage de la page de telechargement ==' -ForegroundColor Cyan
Write-Host ''

if (-not $distDir) {
    Write-Host 'Le dossier ..\dist est introuvable. Lance d''abord "npm run build:win".' -ForegroundColor Red
    exit 1
}

$exe = Get-ChildItem -LiteralPath $distDir -Filter 'Crafter-Setup-*.exe' -File |
       Sort-Object LastWriteTime -Descending |
       Select-Object -First 1

if (-not $exe) {
    Write-Host 'Aucun installeur Crafter-Setup-*.exe trouve dans ..\dist' -ForegroundColor Red
    exit 1
}

Write-Host "Installeur partage : $($exe.Name) ($([math]::Round($exe.Length/1MB,1)) Mo)"

if (-not (Test-Path -LiteralPath $shareDir)) {
    New-Item -ItemType Directory -Force -Path $shareDir | Out-Null
}

$destExe = Join-Path $shareDir $exe.Name
$copyNeeded = $true
if (Test-Path -LiteralPath $destExe) {
    if ((Get-Item $destExe).Length -eq $exe.Length) { $copyNeeded = $false }
}
if ($copyNeeded) {
    Write-Host 'Copie de l''installeur dans _share\ ...'
    Copy-Item -LiteralPath $exe.FullName -Destination $destExe -Force
}

$srcHtml = Join-Path $webDir 'index.html'
$dstHtml = Join-Path $shareDir 'index.html'
$html = [System.IO.File]::ReadAllText($srcHtml, [System.Text.Encoding]::UTF8)
$html = [regex]::Replace($html, '\.\./dist/Crafter-Setup-[0-9.]+\.exe', $exe.Name)
$html = [regex]::Replace($html, 'Crafter-Setup-[0-9.]+\.exe', $exe.Name)
[System.IO.File]::WriteAllText($dstHtml, $html, (New-Object System.Text.UTF8Encoding($false)))

$cf = Join-Path $webDir 'cloudflared.exe'
if (-not (Test-Path -LiteralPath $cf)) {
    Write-Host 'Telechargement de cloudflared (premiere fois, ~25 Mo)...'
    $url = 'https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe'
    try {
        Invoke-WebRequest -Uri $url -OutFile $cf -UseBasicParsing
    } catch {
        Write-Host "Echec du telechargement : $_" -ForegroundColor Red
        exit 1
    }
}

function Get-FreePort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start()
    $p = $l.LocalEndpoint.Port
    $l.Stop()
    return $p
}
$port = Get-FreePort

$serverScript = @'
param([string]$Root, [int]$Port)
$ErrorActionPreference = 'Stop'

$mime = @{
    '.html' = 'text/html; charset=utf-8'
    '.htm'  = 'text/html; charset=utf-8'
    '.css'  = 'text/css; charset=utf-8'
    '.js'   = 'application/javascript; charset=utf-8'
    '.json' = 'application/json; charset=utf-8'
    '.svg'  = 'image/svg+xml'
    '.png'  = 'image/png'
    '.jpg'  = 'image/jpeg'
    '.jpeg' = 'image/jpeg'
    '.gif'  = 'image/gif'
    '.ico'  = 'image/x-icon'
    '.exe'  = 'application/octet-stream'
    '.txt'  = 'text/plain; charset=utf-8'
}

$rootFull = [System.IO.Path]::GetFullPath($Root)
$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()

function Send-Status {
    param($Stream, [int]$Code, [string]$Reason)
    $resp = "HTTP/1.1 $Code $Reason`r`nContent-Length: 0`r`nConnection: close`r`n`r`n"
    $b = [System.Text.Encoding]::ASCII.GetBytes($resp)
    try { $Stream.Write($b, 0, $b.Length); $Stream.Flush() } catch {}
}

while ($true) {
    try {
        $client = $listener.AcceptTcpClient()
    } catch { break }

    $stream = $null
    try {
        $stream = $client.GetStream()
        $stream.ReadTimeout = 5000

        $buf = New-Object byte[] 8192
        $sb  = New-Object System.Text.StringBuilder
        while ($true) {
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($buf, 0, $n))
            if ($sb.ToString().Contains("`r`n`r`n")) { break }
            if ($sb.Length -gt 16384) { break }
        }
        $request = $sb.ToString()
        if ([string]::IsNullOrWhiteSpace($request)) { continue }

        $firstLine = ($request -split "`r`n")[0]
        $parts = $firstLine -split ' '
        if ($parts.Count -lt 2) { Send-Status $stream 400 'Bad Request'; continue }

        $url = $parts[1]
        $rel = [System.Uri]::UnescapeDataString(($url -split '\?')[0]).TrimStart('/')
        if ([string]::IsNullOrWhiteSpace($rel)) { $rel = 'index.html' }
        $rel = $rel -replace '/', '\'

        $full = [System.IO.Path]::GetFullPath((Join-Path $Root $rel))
        if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
            Send-Status $stream 403 'Forbidden'; continue
        }
        if ((Test-Path -LiteralPath $full) -and (Get-Item $full).PSIsContainer) {
            $full = Join-Path $full 'index.html'
        }
        if (-not (Test-Path -LiteralPath $full)) {
            Send-Status $stream 404 'Not Found'; continue
        }

        $ext = [System.IO.Path]::GetExtension($full).ToLower()
        $ct  = $mime[$ext]; if (-not $ct) { $ct = 'application/octet-stream' }
        $size = (Get-Item -LiteralPath $full).Length

        $hdr = "HTTP/1.1 200 OK`r`nContent-Type: $ct`r`nContent-Length: $size`r`nAccept-Ranges: none`r`nConnection: close`r`n"
        if ($ext -eq '.exe') {
            $name = [System.IO.Path]::GetFileName($full)
            $hdr += "Content-Disposition: attachment; filename=`"$name`"`r`n"
        }
        $hdr += "`r`n"
        $hbytes = [System.Text.Encoding]::ASCII.GetBytes($hdr)
        $stream.Write($hbytes, 0, $hbytes.Length)

        $fs = [System.IO.File]::OpenRead($full)
        try {
            $chunk = New-Object byte[] 65536
            while (($r = $fs.Read($chunk, 0, $chunk.Length)) -gt 0) {
                $stream.Write($chunk, 0, $r)
            }
            $stream.Flush()
        } finally {
            $fs.Close()
        }
    } catch {
        try { Send-Status $stream 500 'Internal Server Error' } catch {}
    } finally {
        try { if ($stream) { $stream.Close() } } catch {}
        try { $client.Close() } catch {}
    }
}
'@

Write-Host "Demarrage du serveur local sur 127.0.0.1:$port ..."
$serverJob = Start-Job -ScriptBlock ([scriptblock]::Create($serverScript)) -ArgumentList $shareDir, $port

$ready = $false
$lastErr = $null
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 300
    if ($serverJob.State -eq 'Failed' -or $serverJob.State -eq 'Completed') { break }
    try {
        $r = Invoke-WebRequest -Uri "http://127.0.0.1:$port/" -UseBasicParsing -TimeoutSec 2
        if ($r.StatusCode -eq 200) { $ready = $true; break }
    } catch { $lastErr = $_ }
}
if (-not $ready) {
    Write-Host 'Le serveur local n''a pas demarre.' -ForegroundColor Red
    $jobOut = Receive-Job $serverJob -Keep -ErrorAction SilentlyContinue 2>&1 | Out-String
    if ($jobOut.Trim()) {
        Write-Host '-- Detail du job serveur --' -ForegroundColor DarkRed
        Write-Host $jobOut.Trim() -ForegroundColor DarkRed
    }
    if ($lastErr) {
        Write-Host "-- Derniere erreur de connexion --" -ForegroundColor DarkRed
        Write-Host $lastErr.Exception.Message -ForegroundColor DarkRed
    }
    try { Stop-Job $serverJob -ErrorAction SilentlyContinue } catch {}
    try { Remove-Job $serverJob -Force -ErrorAction SilentlyContinue } catch {}
    exit 1
}

$logFile = Join-Path $webDir 'cloudflared.log'
foreach ($f in @($logFile, "$logFile.out", "$logFile.err")) {
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

function Read-LogShared {
    param([string]$Path)
    try {
        $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $sr = New-Object System.IO.StreamReader($fs)
            return $sr.ReadToEnd()
        } finally {
            $fs.Dispose()
        }
    } catch {
        return $null
    }
}

$cfArgs = @('tunnel', '--url', "http://127.0.0.1:$port", '--no-autoupdate')
$publicUrl = $null
$cfProc = $null
$maxAttempts = 4

for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
    Write-Host ("Ouverture du tunnel public Cloudflare (tentative {0}/{1}) ..." -f $attempt, $maxAttempts)

    foreach ($f in @($logFile, "$logFile.out", "$logFile.err")) {
        if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    }

    $cfProc = Start-Process -FilePath $cf -ArgumentList $cfArgs -NoNewWindow -PassThru `
        -RedirectStandardOutput "$logFile.out" -RedirectStandardError "$logFile.err"

    $cfFailed = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1

        if ($cfProc.HasExited) { $cfFailed = $true; break }

        foreach ($f in @($logFile, "$logFile.out", "$logFile.err")) {
            if (Test-Path -LiteralPath $f) {
                $log = Read-LogShared $f
                if ($log) {
                    $m = [regex]::Match($log, 'https://[a-z0-9-]+\.trycloudflare\.com')
                    if ($m.Success) { $publicUrl = $m.Value; break }
                    if ($log -match 'failed to unmarshal quick Tunnel' -or $log -match 'error code: 1101') {
                        $cfFailed = $true; break
                    }
                }
            }
        }
        if ($publicUrl -or $cfFailed) { break }
    }

    if ($publicUrl) { break }

    Write-Host '  Cloudflare a refuse le tunnel rapide (panne temporaire de leur cote).' -ForegroundColor DarkYellow
    try { if (-not $cfProc.HasExited) { Stop-Process -Id $cfProc.Id -Force } } catch {}

    if ($attempt -lt $maxAttempts) {
        $wait = 5 * $attempt
        Write-Host ("  Nouvel essai dans {0} secondes..." -f $wait) -ForegroundColor DarkYellow
        Start-Sleep -Seconds $wait
    }
}

if (-not $publicUrl) {
    Write-Host ''
    Write-Host 'Impossible d''obtenir l''URL publique apres plusieurs tentatives.' -ForegroundColor Red
    Write-Host 'Le service gratuit trycloudflare.com semble en panne. Reessaye dans quelques minutes.' -ForegroundColor Red
    Write-Host "Detail technique : voir $logFile.err" -ForegroundColor DarkGray
    try { Stop-Job $serverJob -ErrorAction SilentlyContinue } catch {}
    try { Remove-Job $serverJob -Force -ErrorAction SilentlyContinue } catch {}
    exit 1
}

try { Set-Clipboard -Value $publicUrl } catch {}

Write-Host ''
Write-Host '=========================================================' -ForegroundColor Green
Write-Host '  LIEN PARTAGEABLE (envoie-le a ton ami) :' -ForegroundColor Green
Write-Host ''
Write-Host "  $publicUrl" -ForegroundColor Yellow
Write-Host ''
Write-Host '  -> deja copie dans ton presse-papier' -ForegroundColor DarkGray
Write-Host '  -> garde cette fenetre OUVERTE pendant le telechargement'
Write-Host '  -> CTRL+C ou ferme la fenetre pour arreter le partage'
Write-Host '=========================================================' -ForegroundColor Green
Write-Host ''

try {
    while (-not $cfProc.HasExited) { Start-Sleep -Seconds 1 }
} finally {
    Write-Host ''
    Write-Host 'Arret du partage...'
    try { if (-not $cfProc.HasExited) { Stop-Process -Id $cfProc.Id -Force } } catch {}
    try { Stop-Job $serverJob -ErrorAction SilentlyContinue } catch {}
    try { Remove-Job $serverJob -Force -ErrorAction SilentlyContinue } catch {}
}

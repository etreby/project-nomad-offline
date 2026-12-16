#Requires -Version 5.1
<#
  Project NOMAD - One-Command Full Offline External Drive Downloader (Windows)
  Downloads ALL operating systems, ALL apps, and ALL offline resources.
  Run with:
    irm https://raw.githubusercontent.com/etreby/project-nomad-offline/main/download.ps1 | iex
#>

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$REPO_RAW = "https://raw.githubusercontent.com/etreby/project-nomad-offline/main"
$NOMAD_RAW = "https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/main"
$ZIM_URL = "$NOMAD_RAW/install/wikipedia_en_100_mini_2026-01.zim"
$CRANE_URL = "https://github.com/google/go-containerregistry/releases/download/v0.22.1/go-containerregistry_Windows_x86_64.tar.gz"

$CORE_IMAGES = @(
    "ghcr.io/crosstalk-solutions/project-nomad:latest",
    "ghcr.io/crosstalk-solutions/project-nomad-sidecar-updater:latest",
    "ghcr.io/crosstalk-solutions/project-nomad-disk-collector:latest",
    "amir20/dozzle:v10.0",
    "mysql:8.0",
    "redis:7-alpine"
)

$ALL_APP_IMAGES = @(
    "ghcr.io/kiwix/kiwix-serve:3.8.1",
    "qdrant/qdrant:v1.16",
    "ollama/ollama:0.33.3",
    "ghcr.io/gchq/cyberchef:10.24.0",
    "dullage/flatnotes:v5.5.4",
    "learningequality/kolibri:0.19.4",
    "ghcr.io/stirling-tools/s-pdf:2.13.1",
    "filebrowser/filebrowser:v2",
    "linuxserver/calibre-web:0.6.26-ls386",
    "ghcr.io/corentinth/it-tools:2024.10.22-7ca5933",
    "excalidraw/excalidraw:sha-4bfc5bb",
    "ghcr.io/meshtastic/web:2.7.1",
    "ghcr.io/axistem-dev/meshcore-web:v1.45.0",
    "ghcr.io/sysadminsmedia/homebox:0.26.2",
    "vaultwarden/server:1.36.0",
    "jellyfin/jellyfin:10.11.11",
    "ghcr.io/crosstalk-solutions/project-nomad-translate:0.1.2"
)

$OLLAMA_MODELS = @(
    "llama3.1:8b-text-q4_1",
    "deepseek-r1:1.5b",
    "llama3.2:1b-text-q2_K",
    "nomic-embed-text:v1.5"
)

function Write-Banner {
    Clear-Host
    Write-Host ""
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host "       PROJECT NOMAD - FULL OFFLINE EXTERNAL DRIVE DOWNLOADER" -ForegroundColor Cyan
    Write-Host "     All OSes (Win/Mac/Linux) + All 23 Containers + All Resources" -ForegroundColor Gray
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "NOTE: Downloading ALL apps, OS installers, ZIMs, and Maps requires" -ForegroundColor Yellow
    Write-Host "      significant free space (500+ GB recommended) and time." -ForegroundColor Yellow
    Write-Host "      If interrupted, just run the same command again to resume." -ForegroundColor Yellow
    Write-Host ""
}

function Select-SaveFolder {
    Write-Host "Available drives on this PC:" -ForegroundColor Yellow
    try {
        Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -in @('Fixed', 'Removable') } |
            Select-Object DriveLetter, FileSystemLabel, DriveType, @{Name="FreeGB";Expression={[math]::Round($_.SizeRemaining/1GB, 1)}} |
            Format-Table -AutoSize | Out-Host
    } catch {
        Get-PSDrive -PSProvider FileSystem |
            Select-Object Name, @{Name="FreeGB";Expression={[math]::Round($_.Free/1GB, 1)}} |
            Format-Table -AutoSize | Out-Host
    }

    $selected = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = "Select your External Hard Drive (or folder) to save the FULL Project NOMAD Offline Installer"
        $dialog.ShowNewFolderButton = $true
        Write-Host "A folder picker window has opened. Please select your external drive..." -ForegroundColor Green
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $selected = $dialog.SelectedPath
        }
    } catch {
        # Fallback if GUI dialog is unavailable
    }

    if ([string]::IsNullOrWhiteSpace($selected)) {
        $selected = Read-Host "Enter the drive or folder path to save to (example: E:\)"
    }

    if ([string]::IsNullOrWhiteSpace($selected)) {
        throw "No save location selected. Cancelled."
    }

    $selected = $selected.TrimEnd('\')
    if ($selected -notmatch 'NOMAD-OFFLINE$') {
        $selected = Join-Path $selected "NOMAD-OFFLINE"
    }
    return $selected
}

function Get-FileIfMissing($Url, $Dest, $MaxRetries = 5) {
    $parent = Split-Path -Parent $Dest
    if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    if ((Test-Path -LiteralPath $Dest) -and ((Get-Item -LiteralPath $Dest).Length -gt 0)) {
        Write-Host "  [skip] $(Split-Path -Leaf $Dest) already exists" -ForegroundColor DarkGray
        return $true
    }

    $tmp = "$Dest.part"
    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        try {
            $existingBytes = 0
            if (Test-Path $tmp) { $existingBytes = (Get-Item $tmp).Length }

            if ($attempt -eq 1 -and $existingBytes -eq 0) {
                Write-Host "  [download] $(Split-Path -Leaf $Dest)" -ForegroundColor Gray
            } elseif ($existingBytes -gt 0) {
                Write-Host "  [resume from $([math]::Round($existingBytes/1MB,1)) MB] $(Split-Path -Leaf $Dest) (try $attempt/$MaxRetries)" -ForegroundColor Cyan
            } else {
                Write-Host "  [retry $attempt/$MaxRetries] $(Split-Path -Leaf $Dest)" -ForegroundColor Yellow
            }

            $req = [System.Net.HttpWebRequest]::Create($Url)
            $req.UserAgent = "Project-NOMAD-Offline-Downloader/1.0"
            $req.Timeout = 30000
            $req.ReadWriteTimeout = 60000
            $req.AllowAutoRedirect = $true
            if ($existingBytes -gt 0) { $req.AddRange([long]$existingBytes) }

            $resp = $req.GetResponse()
            try {
                $isResume = ($resp.StatusCode -eq [System.Net.HttpStatusCode]::PartialContent)
                $mode = if ($isResume) { [System.IO.FileMode]::Append } else { [System.IO.FileMode]::Create }
                $inStream = $resp.GetResponseStream()
                $outStream = New-Object System.IO.FileStream($tmp, $mode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                try {
                    $buf = New-Object byte[] 1048576
                    while (($read = $inStream.Read($buf, 0, $buf.Length)) -gt 0) {
                        $outStream.Write($buf, 0, $read)
                    }
                } finally {
                    $outStream.Dispose()
                    $inStream.Dispose()
                }
            } finally {
                $resp.Dispose()
            }

            Move-Item -Force $tmp $Dest
            return $true
        } catch {
            $waitSec = [Math]::Min(60, 3 * [Math]::Pow(2, $attempt - 1))
            Write-Host "  [warn] Attempt $attempt/$MaxRetries failed for $(Split-Path -Leaf $Dest): $($_.Exception.Message)" -ForegroundColor Yellow
            if ($attempt -lt $MaxRetries) {
                Write-Host "         Waiting ${waitSec}s before retrying..." -ForegroundColor DarkYellow
                Start-Sleep -Seconds $waitSec
            }
        }
    }
    Write-Host "  [error] Gave up on $Url after $MaxRetries attempts (partial file kept for next run)." -ForegroundColor Red
    return $false
}

function Expand-FileFromTarGz($TarGzPath, $TargetFileName, $OutFilePath) {
    $fs = [System.IO.File]::OpenRead($TarGzPath)
    $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Decompress)
    try {
        $hdr = New-Object byte[] 512
        while ($true) {
            $read = 0
            while ($read -lt 512) {
                $n = $gz.Read($hdr, $read, 512 - $read)
                if ($n -le 0) { return }
                $read += $n
            }
            $name = ([System.Text.Encoding]::ASCII.GetString($hdr, 0, 100)).Trim([char]0)
            if ([string]::IsNullOrEmpty($name)) { break }
            $sizeOctal = ([System.Text.Encoding]::ASCII.GetString($hdr, 124, 12)).Trim([char]0, ' ')
            $size = if ($sizeOctal) { [Convert]::ToInt64($sizeOctal, 8) } else { 0 }
            $pad = (512 - ($size % 512)) % 512
            $isMatch = ($name -eq $TargetFileName -or $name -like "*/$TargetFileName")
            if ($isMatch -and $size -gt 0) {
                $out = [System.IO.File]::Create($OutFilePath)
                try {
                    $buf = New-Object byte[] 65536
                    $rem = $size
                    while ($rem -gt 0) {
                        $toRead = [Math]::Min($buf.Length, $rem)
                        $n = $gz.Read($buf, 0, $toRead)
                        if ($n -le 0) { break }
                        $out.Write($buf, 0, $n)
                        $rem -= $n
                    }
                } finally { $out.Dispose() }
                return
            } else {
                $skip = $size + $pad
                $buf = New-Object byte[] 65536
                while ($skip -gt 0) {
                    $toRead = [Math]::Min($buf.Length, $skip)
                    $n = $gz.Read($buf, 0, $toRead)
                    if ($n -le 0) { break }
                    $skip -= $n
                }
            }
        }
    } finally {
        $gz.Dispose()
        $fs.Dispose()
    }
}

function Get-CraneExe {
    $craneDir = Join-Path $env:TEMP "nomad-crane-v0.22.1"
    $craneExe = Join-Path $craneDir "crane.exe"
    if (Test-Path $craneExe) { return $craneExe }

    New-Item -ItemType Directory -Force -Path $craneDir | Out-Null
    $tgz = Join-Path $craneDir "crane.tar.gz"
    Write-Host "Downloading portable image tool (crane.exe)..." -ForegroundColor Yellow
    Invoke-WebRequest -Uri $CRANE_URL -OutFile $tgz -UseBasicParsing
    if (Get-Command tar.exe -ErrorAction SilentlyContinue) {
        tar.exe -xzf $tgz -C $craneDir crane.exe
    } else {
        Expand-FileFromTarGz $tgz "crane.exe" $craneExe
    }
    if (-not (Test-Path $craneExe)) {
        throw "Failed to extract crane.exe from $tgz"
    }
    return $craneExe
}

function Save-DockerImage($CraneExe, $Image, $Arch, $DestTar, $MaxRetries = 3) {
    $parent = Split-Path -Parent $DestTar
    if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    if ((Test-Path $DestTar) -and ((Get-Item $DestTar).Length -gt 0)) {
        Write-Host "  [skip] $(Split-Path -Leaf $DestTar) already exists" -ForegroundColor DarkGray
        return $true
    }
    $tmp = "$DestTar.part"
    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        Write-Host "  [pull $Arch] $Image (try $attempt/$MaxRetries)" -ForegroundColor Cyan
        if (Test-Path $tmp) { Remove-Item -Force $tmp }
        & $CraneExe pull --platform "linux/$Arch" $Image $tmp
        if ($LASTEXITCODE -eq 0 -and (Test-Path $tmp) -and ((Get-Item $tmp).Length -gt 0)) {
            Move-Item -Force $tmp $DestTar
            return $true
        }
        if (Test-Path $tmp) { Remove-Item -Force $tmp }
        if ($attempt -lt $MaxRetries) {
            $waitSec = 5 * $attempt
            Write-Host "  [warn] Pull failed; retrying in ${waitSec}s..." -ForegroundColor Yellow
            Start-Sleep -Seconds $waitSec
        }
    }
    Write-Host "  [warn] Could not pull $Image ($Arch) after $MaxRetries attempts" -ForegroundColor Yellow
    return $false
}

function Get-UrlsFromCollection($CollectionName) {
    $url = "$NOMAD_RAW/collections/$CollectionName"
    try {
        $text = (Invoke-WebRequest -Uri $url -UseBasicParsing).Content
        $matches = [regex]::Matches($text, 'https?://[^\s"<>\\]+')
        return ($matches | ForEach-Object { $_.Value } | Select-Object -Unique)
    } catch {
        Write-Host "  [warn] Could not fetch $CollectionName" -ForegroundColor Yellow
        return @()
    }
}

function Save-OllamaModel($ModelTag, $ModelsRoot) {
    $parts = $ModelTag -split ':', 2
    $modelName = $parts[0]
    $tag = if ($parts.Count -gt 1) { $parts[1] } else { "latest" }
    $manifestUrl = "https://registry.ollama.ai/v2/library/$modelName/manifests/$tag"
    $manifestDest = Join-Path $ModelsRoot "manifests\registry.ollama.ai\library\$modelName\$tag"
    $manifestDir = Split-Path -Parent $manifestDest
    if (-not (Test-Path $manifestDir)) { New-Item -ItemType Directory -Force -Path $manifestDir | Out-Null }

    Write-Host "  [model] $ModelTag" -ForegroundColor Cyan
    try {
        $headers = @{ Accept = "application/vnd.docker.distribution.manifest.v2+json" }
        $raw = (Invoke-WebRequest -Uri $manifestUrl -Headers $headers -UseBasicParsing).Content
        [System.IO.File]::WriteAllText($manifestDest, $raw, [System.Text.UTF8Encoding]::new($false))
        $json = $raw | ConvertFrom-Json
        $digests = @($json.config.digest) + ($json.layers | ForEach-Object { $_.digest })
        foreach ($d in ($digests | Where-Object { $_ } | Select-Object -Unique)) {
            $blobFile = $d -replace ':', '-'
            $blobUrl = "https://registry.ollama.ai/v2/library/$modelName/blobs/$d"
            $blobDest = Join-Path $ModelsRoot "blobs\$blobFile"
            Get-FileIfMissing $blobUrl $blobDest | Out-Null
        }
    } catch {
        Write-Host "  [warn] Failed to download Ollama model $ModelTag : $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

Write-Banner
$DestRoot = Select-SaveFolder
Write-Host ""
Write-Host "Saving FULL offline bundle to: $DestRoot" -ForegroundColor Green
New-Item -ItemType Directory -Force -Path $DestRoot | Out-Null

# 1. Templates
Write-Host "`n[1/5] Downloading installer scripts and offline guide (Windows, macOS, Linux)..." -ForegroundColor Yellow
$templateFiles = @(
    "START-HERE.html",
    "README.txt",
    "INSTALL-WINDOWS.bat",
    "START-NOMAD-WINDOWS.bat",
    "STOP-NOMAD-WINDOWS.bat",
    "INSTALL-MAC.command",
    "START-NOMAD-MAC.command",
    "STOP-NOMAD-MAC.command",
    "INSTALL-LINUX.sh",
    "START-NOMAD-LINUX.sh",
    "STOP-NOMAD-LINUX.sh",
    "compose/compose.desktop.yml",
    "compose/compose.linux.yml"
)
foreach ($tf in $templateFiles) {
    Get-FileIfMissing "$REPO_RAW/templates/$tf" (Join-Path $DestRoot ($tf -replace '/', '\')) | Out-Null
}

# 2. All Offline Docker Installers (Windows, macOS, Linux)
Write-Host "`n[2/5] Downloading offline Docker installers for ALL operating systems..." -ForegroundColor Yellow
Get-FileIfMissing "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe" (Join-Path $DestRoot "installers\windows\DockerDesktopInstaller.exe") | Out-Null
Get-FileIfMissing "https://desktop.docker.com/mac/main/arm64/Docker.dmg" (Join-Path $DestRoot "installers\macos\Docker-arm64.dmg") | Out-Null
Get-FileIfMissing "https://desktop.docker.com/mac/main/amd64/Docker.dmg" (Join-Path $DestRoot "installers\macos\Docker-amd64.dmg") | Out-Null

$arches = @("amd64", "arm64")
foreach ($arch in $arches) {
    $poolUrl = "https://download.docker.com/linux/ubuntu/dists/noble/pool/stable/$arch/"
    try {
        $html = (Invoke-WebRequest -Uri $poolUrl -UseBasicParsing).Content
        $hrefs = [regex]::Matches($html, 'href="([^"]+\.deb)"') | ForEach-Object { $_.Groups[1].Value }
        foreach ($prefix in @("containerd.io_", "docker-ce-cli_", "docker-ce_", "docker-buildx-plugin_", "docker-compose-plugin_")) {
            $latest = $hrefs | Where-Object { $_ -like "$prefix*" } | Sort-Object | Select-Object -Last 1
            if ($latest) {
                Get-FileIfMissing ($poolUrl + $latest) (Join-Path $DestRoot "installers\linux\debs\$arch\$latest") | Out-Null
            }
        }
    } catch {
        Write-Host "  [warn] Could not fetch Linux .deb index for $arch" -ForegroundColor Yellow
    }
}

# 3. All Docker Images (Core + All 17 Supply Depot Apps, amd64 + arm64)
Write-Host "`n[3/5] Downloading ALL Docker container images (amd64 + arm64)..." -ForegroundColor Yellow
$craneExe = Get-CraneExe
foreach ($arch in $arches) {
    foreach ($img in $CORE_IMAGES) {
        $safe = ($img -replace '[^a-zA-Z0-9._-]+', '_') + ".tar"
        Save-DockerImage $craneExe $img $arch (Join-Path $DestRoot "images\$arch\core\$safe") | Out-Null
    }
    foreach ($img in $ALL_APP_IMAGES) {
        $safe = ($img -replace '[^a-zA-Z0-9._-]+', '_') + ".tar"
        Save-DockerImage $craneExe $img $arch (Join-Path $DestRoot "images\$arch\apps\$safe") | Out-Null
    }
}

# 4. All ZIM Knowledge Libraries (Starter + Wikipedia + Kiwix Categories)
Write-Host "`n[4/5] Downloading ALL offline ZIM libraries (Wikipedia, Medicine, Survival, Education)..." -ForegroundColor Yellow
Get-FileIfMissing $ZIM_URL (Join-Path $DestRoot "content\zim\wikipedia_en_100_mini_2026-01.zim") | Out-Null
$zimUrls = @()
$zimUrls += Get-UrlsFromCollection "wikipedia.json"
$zimUrls += Get-UrlsFromCollection "kiwix-categories.json"
$zimUrls = $zimUrls | Where-Object { $_ -match '\.zim$' } | Select-Object -Unique
foreach ($zu in $zimUrls) {
    $fname = [System.IO.Path]::GetFileName(($zu -split '\?')[0])
    Get-FileIfMissing $zu (Join-Path $DestRoot "content\zim\$fname") | Out-Null
}

# 5. All Offline Maps (.pmtiles)
Write-Host "`n[5/6] Downloading ALL offline ProtoMaps (.pmtiles)..." -ForegroundColor Yellow
$mapUrls = (Get-UrlsFromCollection "maps.json") | Where-Object { $_ -match '\.pmtiles$' } | Select-Object -Unique
foreach ($mu in $mapUrls) {
    $fname = [System.IO.Path]::GetFileName(($mu -split '\?')[0])
    Get-FileIfMissing $mu (Join-Path $DestRoot "content\maps\$fname") | Out-Null
}

# 6. Default Ollama AI Models
Write-Host "`n[6/6] Downloading Project NOMAD default Ollama AI models..." -ForegroundColor Yellow
$ollamaModelsRoot = Join-Path $DestRoot "content\ollama\models"
foreach ($m in $OLLAMA_MODELS) {
    Save-OllamaModel $m $ollamaModelsRoot
}

Write-Host ""
Write-Host "========================================================================" -ForegroundColor Green
Write-Host "  FULL DOWNLOAD COMPLETE!" -ForegroundColor Green
Write-Host "  Saved to: $DestRoot" -ForegroundColor Green
Write-Host "  On any offline computer, open START-HERE.html or double-click" -ForegroundColor Green
Write-Host "  INSTALL-WINDOWS.bat / INSTALL-MAC.command / INSTALL-LINUX.sh." -ForegroundColor Green
Write-Host "========================================================================" -ForegroundColor Green
Write-Host ""
Start-Process (Join-Path $DestRoot "START-HERE.html")

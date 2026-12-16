#Requires -Version 5.1
<#
  Project NOMAD - One-Command Offline Drive Downloader (Windows)
  Run with:
    irm https://raw.githubusercontent.com/etreby/project-nomad-offline/main/download.ps1 | iex
#>

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$REPO_RAW = "https://raw.githubusercontent.com/etreby/project-nomad-offline/main"
$ZIM_URL = "https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/main/install/wikipedia_en_100_mini_2026-01.zim"
$CRANE_URL = "https://github.com/google/go-containerregistry/releases/download/v0.22.1/go-containerregistry_Windows_x86_64.tar.gz"

$CORE_IMAGES = @(
    "ghcr.io/crosstalk-solutions/project-nomad:latest",
    "ghcr.io/crosstalk-solutions/project-nomad-sidecar-updater:latest",
    "ghcr.io/crosstalk-solutions/project-nomad-disk-collector:latest",
    "amir20/dozzle:v10.0",
    "mysql:8.0",
    "redis:7-alpine"
)

$ESSENTIAL_IMAGES = @(
    "ghcr.io/kiwix/kiwix-serve:3.8.1",
    "qdrant/qdrant:v1.16",
    "ollama/ollama:0.33.3",
    "ghcr.io/gchq/cyberchef:10.24.0",
    "dullage/flatnotes:v5.5.4",
    "learningequality/kolibri:0.19.4"
)

$EXTRA_IMAGES = @(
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

function Write-Banner {
    Clear-Host
    Write-Host ""
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host "          PROJECT NOMAD - EXTERNAL DRIVE OFFLINE DOWNLOADER" -ForegroundColor Cyan
    Write-Host "              Knowledge That Never Goes Offline" -ForegroundColor Gray
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Select-SaveFolder {
    Write-Host "Available drives on this PC:" -ForegroundColor Yellow
    try {
        Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -in @('Fixed', 'Removable') } |
            Select-Object DriveLetter, FileSystemLabel, DriveType, @{Name="FreeGB";Expression={[math]::Round($_.SizeRemaining/1GB, 1)}} |
            Format-Table -AutoSize
    } catch {
        Get-PSDrive -PSProvider FileSystem |
            Select-Object Name, @{Name="FreeGB";Expression={[math]::Round($_.Free/1GB, 1)}} |
            Format-Table -AutoSize
    }

    $selected = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = "Select your External Hard Drive (or folder) to save the Project NOMAD Offline Installer"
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

function Get-FileIfMissing($Url, $Dest) {
    $parent = Split-Path -Parent $Dest
    if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    if ((Test-Path $Dest) -and ((Get-Item $Dest).Length -gt 0)) {
        Write-Host "  [skip] $(Split-Path -Leaf $Dest) already exists" -ForegroundColor DarkGray
        return
    }
    Write-Host "  [download] $(Split-Path -Leaf $Dest)" -ForegroundColor Gray
    $tmp = "$Dest.part"
    Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing
    Move-Item -Force $tmp $Dest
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

function Save-DockerImage($CraneExe, $Image, $Arch, $DestTar) {
    $parent = Split-Path -Parent $DestTar
    if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    if ((Test-Path $DestTar) -and ((Get-Item $DestTar).Length -gt 0)) {
        Write-Host "  [skip] $(Split-Path -Leaf $DestTar) already exists" -ForegroundColor DarkGray
        return $true
    }
    Write-Host "  [pull $Arch] $Image" -ForegroundColor Cyan
    $tmp = "$DestTar.part"
    & $CraneExe pull --platform "linux/$Arch" $Image $tmp
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [warn] Could not pull $Image ($Arch)" -ForegroundColor Yellow
        if (Test-Path $tmp) { Remove-Item -Force $tmp }
        return $false
    }
    Move-Item -Force $tmp $DestTar
    return $true
}

Write-Banner
$DestRoot = Select-SaveFolder
Write-Host ""
Write-Host "Saving offline installer to: $DestRoot" -ForegroundColor Green
Write-Host ""

Write-Host "Choose which apps to include:" -ForegroundColor Yellow
Write-Host "  1) Essential (Recommended) - Command Center + Wikipedia (Kiwix), AI (Ollama + Qdrant), Khan Academy (Kolibri), CyberChef, FlatNotes"
Write-Host "  2) Core Only               - Command Center management UI only (smallest download)"
Write-Host "  3) Full Supply Depot       - Everything in Essential + all 11 extra apps (Jellyfin, Calibre-Web, Stirling-PDF, Vaultwarden, etc.)"
$profileChoice = Read-Host "Enter 1, 2, or 3 [1]"
if ([string]::IsNullOrWhiteSpace($profileChoice)) { $profileChoice = "1" }

Write-Host ""
Write-Host "Choose target computers:" -ForegroundColor Yellow
Write-Host "  1) Windows PC (Recommended / Fastest)"
Write-Host "  2) All Computers (Windows + macOS Apple Silicon/Intel + Linux Ubuntu/Debian)"
$osChoice = Read-Host "Enter 1 or 2 [1]"
if ([string]::IsNullOrWhiteSpace($osChoice)) { $osChoice = "1" }

New-Item -ItemType Directory -Force -Path $DestRoot | Out-Null

# 1. Download templates
Write-Host "`n[1/4] Downloading installer scripts and offline guide..." -ForegroundColor Yellow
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
    Get-FileIfMissing "$REPO_RAW/templates/$tf" (Join-Path $DestRoot ($tf -replace '/', '\'))
}

# 2. Download starter Wikipedia ZIM
Write-Host "`n[2/4] Downloading starter offline Wikipedia library..." -ForegroundColor Yellow
Get-FileIfMissing $ZIM_URL (Join-Path $DestRoot "content\zim\wikipedia_en_100_mini_2026-01.zim")

# 3. Download offline Docker installers
Write-Host "`n[3/4] Downloading offline Docker Desktop installer(s)..." -ForegroundColor Yellow
Get-FileIfMissing "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe" (Join-Path $DestRoot "installers\windows\DockerDesktopInstaller.exe")

$arches = @("amd64")
if ($osChoice -eq "2") {
    $arches = @("amd64", "arm64")
    Get-FileIfMissing "https://desktop.docker.com/mac/main/arm64/Docker.dmg" (Join-Path $DestRoot "installers\macos\Docker-arm64.dmg")
    Get-FileIfMissing "https://desktop.docker.com/mac/main/amd64/Docker.dmg" (Join-Path $DestRoot "installers\macos\Docker-amd64.dmg")
    foreach ($arch in $arches) {
        $poolUrl = "https://download.docker.com/linux/ubuntu/dists/noble/pool/stable/$arch/"
        try {
            $html = (Invoke-WebRequest -Uri $poolUrl -UseBasicParsing).Content
            $hrefs = [regex]::Matches($html, 'href="([^"]+\.deb)"') | ForEach-Object { $_.Groups[1].Value }
            foreach ($prefix in @("containerd.io_", "docker-ce-cli_", "docker-ce_", "docker-buildx-plugin_", "docker-compose-plugin_")) {
                $latest = $hrefs | Where-Object { $_ -like "$prefix*" } | Sort-Object | Select-Object -Last 1
                if ($latest) {
                    Get-FileIfMissing ($poolUrl + $latest) (Join-Path $DestRoot "installers\linux\debs\$arch\$latest")
                }
            }
        } catch {
            Write-Host "  [warn] Could not fetch Linux .deb index for $arch" -ForegroundColor Yellow
        }
    }
}

# 4. Pull & save Docker images
Write-Host "`n[4/4] Downloading offline software images (this may take a while)..." -ForegroundColor Yellow
$craneExe = Get-CraneExe

$appImages = @()
if ($profileChoice -eq "1" -or $profileChoice -eq "3") { $appImages += $ESSENTIAL_IMAGES }
if ($profileChoice -eq "3") { $appImages += $EXTRA_IMAGES }

foreach ($arch in $arches) {
    foreach ($img in $CORE_IMAGES) {
        $safe = ($img -replace '[^a-zA-Z0-9._-]+', '_') + ".tar"
        Save-DockerImage $craneExe $img $arch (Join-Path $DestRoot "images\$arch\core\$safe") | Out-Null
    }
    foreach ($img in $appImages) {
        $safe = ($img -replace '[^a-zA-Z0-9._-]+', '_') + ".tar"
        Save-DockerImage $craneExe $img $arch (Join-Path $DestRoot "images\$arch\apps\$safe") | Out-Null
    }
}

Write-Host ""
Write-Host "========================================================================" -ForegroundColor Green
Write-Host "  DOWNLOAD COMPLETE!" -ForegroundColor Green
Write-Host "  Saved to: $DestRoot" -ForegroundColor Green
Write-Host "  On the offline computer, open START-HERE.html or double-click" -ForegroundColor Green
Write-Host "  INSTALL-WINDOWS.bat (or INSTALL-MAC.command / INSTALL-LINUX.sh)." -ForegroundColor Green
Write-Host "========================================================================" -ForegroundColor Green
Write-Host ""
Start-Process (Join-Path $DestRoot "START-HERE.html")

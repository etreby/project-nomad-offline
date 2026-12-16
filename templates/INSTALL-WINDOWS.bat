@echo off
setlocal EnableDelayedExpansion
title Project NOMAD - Offline Windows Installer
cd /d "%~dp0"
set "BUNDLE_DIR=%~dp0"

echo.
echo ========================================================================
echo                  PROJECT NOMAD - OFFLINE INSTALLER (WINDOWS)
echo              Knowledge That Never Goes Offline (projectnomad.us)
echo ========================================================================
echo.
echo This installer works completely OFFLINE from your external hard drive.
echo.

:: 1. Check / Install Docker Desktop
where docker >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo [Step 1/5] Docker is not installed yet.
    if exist "%BUNDLE_DIR%installers\windows\DockerDesktopInstaller.exe" (
        echo.
        echo Launching the offline Docker Desktop installer...
        echo Please follow any prompts on screen. If Windows asks you to restart,
        echo restart your PC and then double-click INSTALL-WINDOWS.bat again!
        echo.
        pause
        start /wait "" "%BUNDLE_DIR%installers\windows\DockerDesktopInstaller.exe" install --accept-license
        where docker >nul 2>&1
        if !ERRORLEVEL! neq 0 (
            echo.
            echo Docker Desktop was installed, but a Windows restart or sign-out is required.
            echo Please restart your computer, open Docker Desktop once, and then run
            echo INSTALL-WINDOWS.bat again.
            pause
            exit /b 1
        )
    ) else (
        echo [ERROR] Docker is not installed and DockerDesktopInstaller.exe was not found
        echo         in "%BUNDLE_DIR%installers\windows\".
        pause
        exit /b 1
    )
) else (
    echo [Step 1/5] Docker is already installed.
)

:: 2. Ensure Docker Desktop is running
docker info >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo [Step 2/5] Starting Docker Desktop... (this may take up to 2 minutes)
    if exist "C:\Program Files\Docker\Docker\Docker Desktop.exe" (
        start "" "C:\Program Files\Docker\Docker\Docker Desktop.exe"
    ) else (
        echo Please start Docker Desktop manually now, then press any key.
        pause
    )
    set /a WAIT_COUNT=0
    :wait_docker
    timeout /t 3 /nobreak >nul
    docker info >nul 2>&1
    if %ERRORLEVEL% equ 0 goto docker_ready
    set /a WAIT_COUNT+=1
    if !WAIT_COUNT! geq 40 (
        echo [ERROR] Docker Desktop did not become ready in time.
        echo Please make sure Docker Desktop is running and try again.
        pause
        exit /b 1
    )
    echo    Still waiting for Docker Desktop... (!WAIT_COUNT!/40)
    goto wait_docker
)
:docker_ready
echo [Step 2/5] Docker Desktop is running!

:: 3. Choose install location
set "DEFAULT_DIR=%USERPROFILE%\project-nomad"
echo.
echo Where should Project NOMAD store its files and knowledge library?
echo Press ENTER to use the recommended location: %DEFAULT_DIR%
set /p "INSTALL_DIR=Install folder [%DEFAULT_DIR%]: "
if "%INSTALL_DIR%"=="" set "INSTALL_DIR=%DEFAULT_DIR%"

if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"
if not exist "%INSTALL_DIR%\storage\logs" mkdir "%INSTALL_DIR%\storage\logs"
if not exist "%INSTALL_DIR%\storage\zim" mkdir "%INSTALL_DIR%\storage\zim"
if not exist "%INSTALL_DIR%\storage\maps" mkdir "%INSTALL_DIR%\storage\maps"
if not exist "%INSTALL_DIR%\mysql" mkdir "%INSTALL_DIR%\mysql"
if not exist "%INSTALL_DIR%\redis" mkdir "%INSTALL_DIR%\redis"

:: 4. Load offline Docker images
echo.
echo [Step 3/5] Loading offline software images into Docker...
echo (This may take several minutes depending on your drive speed. Please wait.)
echo.
set "IMAGE_COUNT=0"
for %%D in ("%BUNDLE_DIR%images\amd64\core" "%BUNDLE_DIR%images\amd64\apps") do (
    if exist "%%~D" (
        for %%F in ("%%~D\*.tar" "%%~D\*.tar.gz") do (
            echo   Loading image: %%~nxF
            docker load -i "%%F"
            if !ERRORLEVEL! neq 0 (
                echo [WARNING] Failed to load %%~nxF
            )
            set /a IMAGE_COUNT+=1
        )
    )
)
if %IMAGE_COUNT% equ 0 (
    echo [ERROR] No offline image files found in "%BUNDLE_DIR%images\amd64\".
    pause
    exit /b 1
)

:: 5. Configure compose.yml & copy starter content
echo.
echo [Step 4/5] Configuring Project NOMAD...
if not exist "%INSTALL_DIR%\compose.yml" (
    powershell -NoProfile -Command ^
      "$ErrorActionPreference = 'Stop';" ^
      "$tpl = Get-Content -Raw '%BUNDLE_DIR%compose\compose.desktop.yml';" ^
      "$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create();" ^
      "function New-Pass { $b = New-Object byte[] 24; $rng.GetBytes($b); return ([Convert]::ToBase64String($b) -replace '[^a-zA-Z0-9]','').Substring(0,24) };" ^
      "$appKey = (New-Pass) + (New-Pass).Substring(0,8);" ^
      "$rootPw = New-Pass; $dbPw = New-Pass;" ^
      "$storagePath = ('%INSTALL_DIR%\storage' -replace '\\','/');" ^
      "$out = $tpl.Replace('__NOMAD_STORAGE_PATH__', $storagePath).Replace('URL=replaceme','URL=http://localhost:8080').Replace('APP_KEY=replaceme','APP_KEY='+$appKey).Replace('MYSQL_ROOT_PASSWORD=replaceme','MYSQL_ROOT_PASSWORD='+$rootPw).Replace('DB_PASSWORD=replaceme','DB_PASSWORD='+$dbPw).Replace('MYSQL_PASSWORD=replaceme','MYSQL_PASSWORD='+$dbPw);" ^
      "Set-Content -Path '%INSTALL_DIR%\compose.yml' -Value $out -Encoding UTF8"
) else (
    echo   Existing compose.yml found; keeping your existing passwords and settings.
)

if exist "%BUNDLE_DIR%content\zim\*.zim" (
    echo   Copying offline ZIM libraries...
    xcopy /Y /D "%BUNDLE_DIR%content\zim\*.zim" "%INSTALL_DIR%\storage\zim\" >nul
)
if exist "%BUNDLE_DIR%content\maps\*.pmtiles" (
    echo   Copying offline maps...
    xcopy /Y /D "%BUNDLE_DIR%content\maps\*.pmtiles" "%INSTALL_DIR%\storage\maps\" >nul
)
if exist "%BUNDLE_DIR%content\ollama\models" (
    echo   Copying offline AI models...
    if not exist "%INSTALL_DIR%\storage\ollama\models" mkdir "%INSTALL_DIR%\storage\ollama\models"
    xcopy /E /I /Y /D "%BUNDLE_DIR%content\ollama\models\*" "%INSTALL_DIR%\storage\ollama\models\" >nul
)

echo %INSTALL_DIR%> "%USERPROFILE%\.nomad_install_dir"

:: 6. Start Project NOMAD
echo.
echo [Step 5/5] Starting Project NOMAD...
docker compose -p project-nomad -f "%INSTALL_DIR%\compose.yml" up -d
if %ERRORLEVEL% neq 0 (
    echo.
    echo [ERROR] Project NOMAD failed to start. Check Docker Desktop and try again.
    pause
    exit /b 1
)

echo.
echo Waiting for Project NOMAD Command Center to finish booting...
powershell -NoProfile -Command ^
  "for ($i=0; $i -lt 45; $i++) { try { $r = Invoke-WebRequest -Uri 'http://localhost:8080/api/health' -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } } catch {}; Start-Sleep -Seconds 2 }"

echo.
echo ========================================================================
echo   SUCCESS! Project NOMAD is installed and running offline!
echo   Open in your browser: http://localhost:8080
echo   Installed at: %INSTALL_DIR%
echo ========================================================================
echo.
start http://localhost:8080
pause

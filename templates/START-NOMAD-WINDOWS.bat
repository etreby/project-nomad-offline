@echo off
title Start Project NOMAD
set "INSTALL_DIR=%USERPROFILE%\project-nomad"
if exist "%USERPROFILE%\.nomad_install_dir" (
    set /p INSTALL_DIR=<"%USERPROFILE%\.nomad_install_dir"
)
if not exist "%INSTALL_DIR%\compose.yml" (
    echo Project NOMAD is not installed yet. Please run INSTALL-WINDOWS.bat first.
    pause
    exit /b 1
)
docker info >nul 2>&1
if %ERRORLEVEL% neq 0 (
    if exist "C:\Program Files\Docker\Docker\Docker Desktop.exe" (
        echo Starting Docker Desktop...
        start "" "C:\Program Files\Docker\Docker\Docker Desktop.exe"
        timeout /t 15 /nobreak >nul
    )
)
echo Starting Project NOMAD from %INSTALL_DIR%...
docker compose -p project-nomad -f "%INSTALL_DIR%\compose.yml" up -d
start http://localhost:8080
pause

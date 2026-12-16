@echo off
title Stop Project NOMAD
set "INSTALL_DIR=%USERPROFILE%\project-nomad"
if exist "%USERPROFILE%\.nomad_install_dir" (
    set /p INSTALL_DIR=<"%USERPROFILE%\.nomad_install_dir"
)
if not exist "%INSTALL_DIR%\compose.yml" (
    echo Project NOMAD compose.yml not found at %INSTALL_DIR%.
    pause
    exit /b 1
)
echo Stopping Project NOMAD...
docker compose -p project-nomad -f "%INSTALL_DIR%\compose.yml" down
echo Project NOMAD stopped.
pause

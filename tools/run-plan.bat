@echo off
setlocal
set "REPO_ROOT=%~dp0.."
cd /d "%REPO_ROOT%"

if "%~1"=="" (
    echo Usage: tools\run-plan.bat ^<path\to\your.plan.txt^>
    echo.
    echo Self-elevates to Administrator, previews the plan with -DryRun, asks for YES
    echo confirmation, and then backs up and applies with a Windows System Restore Point.
    exit /b 2
)

set "PLAN_PATH=%~f1"
if not exist "%PLAN_PATH%" (
    echo [ERROR] Plan file not found: "%PLAN_PATH%"
    exit /b 1
)

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator privileges ^(UAC^) to preview and apply "%PLAN_PATH%"...
    powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '\"%PLAN_PATH%\"' -Verb RunAs"
    exit /b %errorlevel%
)

set /p CYP_VER=<"%REPO_ROOT%\VERSION"
title CleanYourPC v%CYP_VER% - Plan Runner (Admin)
echo ========================================================================
echo   CleanYourPC v%CYP_VER% - Self-Elevating Plan Runner ^(Admin^)
echo   Plan: %PLAN_PATH%
echo ========================================================================
echo.
echo [STEP 1/2] Running Dry-Run Preview ^(zero changes^)...
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%REPO_ROOT%\tools\cleanyourpc.ps1" -ProfilePath "%PLAN_PATH%" -ApplyProfile -DryRun
if %errorlevel% neq 0 (
    echo.
    echo [ERROR] Dry-Run preview failed ^(exit %errorlevel%^). Nothing was changed.
    pause
    exit /b %errorlevel%
)

echo.
set "CONFIRM="
set /p CONFIRM=Type YES to create a backup + System Restore Point and apply this plan: 
if not "%CONFIRM%"=="YES" (
    echo Cancelled. Nothing was modified.
    pause
    exit /b 0
)

echo.
echo [STEP 2/2] Backing up and applying plan...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%REPO_ROOT%\tools\cleanyourpc.ps1" -ProfilePath "%PLAN_PATH%" -ApplyProfile -CreateRestorePoint
echo.
pause
endlocal
exit /b %errorlevel%

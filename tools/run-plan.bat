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
    set "CYP_SELF=%~f0"
    powershell.exe -NoProfile -Command "Start-Process -FilePath $env:CYP_SELF -ArgumentList ('\"' + $env:PLAN_PATH + '\"') -Verb RunAs"
    exit /b %errorlevel%
)

set /p CYP_VER=<"%REPO_ROOT%\VERSION"
title CleanYourPC v%CYP_VER% - Plan Runner (Admin)
echo ========================================================================
echo   CleanYourPC v%CYP_VER% - Self-Elevating Plan Runner ^(Admin^)
echo   Plan: "%PLAN_PATH%"
echo ========================================================================
echo.
echo [STEP 1/2] Running Dry-Run Preview ^(zero changes^)...
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%REPO_ROOT%\tools\cleanyourpc.ps1" -ProfilePath "%PLAN_PATH%" -ApplyProfile -DryRun
set "RC=%errorlevel%"
if %RC% neq 0 (
    echo.
    echo [ERROR] Dry-Run preview failed ^(exit %RC%^). Nothing was changed.
    pause
    endlocal & exit /b %RC%
)

echo.
set "CONFIRM="
set /p CONFIRM=Type YES to create a backup + System Restore Point and apply this plan: 
if not "%CONFIRM%"=="YES" (
    echo Cancelled. Nothing was modified.
    pause
    endlocal & exit /b 0
)

echo.
echo [STEP 2/2] Backing up and applying plan...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%REPO_ROOT%\tools\cleanyourpc.ps1" -ProfilePath "%PLAN_PATH%" -ApplyProfile -CreateRestorePoint
set "RC=%errorlevel%"
echo.
pause
endlocal & exit /b %RC%

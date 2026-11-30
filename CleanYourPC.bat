@echo off
setlocal
title CleanYourPC v0.4.0 - Offline Interactive Windows 10/11 Optimizer
cd /d "%~dp0"

:menu
cls
echo ========================================================================
echo   CleanYourPC v0.4.0  ^|  100%% Offline  ^|  Win 10 ^& 11  ^|  Any PC Brand
echo   Every change is opt-in, backed up, and reversible. Use at own risk.
echo ========================================================================
echo.
echo   [1] Interactive 1-by-1 Preview (Dry-Run - changes NOTHING)
echo   [2] Interactive 1-by-1 Clean ^& Tune (Auto-Backup + Apply selected)
echo   [3] Deep Discovery Mode (Also review uncataloged Store apps ^& Startup)
echo   [4] Read-Only PC Audit ^& Hidden Performance Traps Report
echo   [5] Restore From Backup (1-Click Full Rollback)
echo   [H] Beginner's Guide ^& Plain-English Glossary (Offline Help)
echo   [6] Exit
echo.
echo   Tip: During review, press [I] on any item for a plain-English Info Card!
echo.
set /p choice=Choose an option (1-6, or H): 

if "%choice%"=="1" goto dryrun
if "%choice%"=="2" goto apply
if "%choice%"=="3" goto deep
if "%choice%"=="4" goto audit
if "%choice%"=="5" goto restore
if /I "%choice%"=="H" goto helpguide
if "%choice%"=="6" goto end
goto menu

:dryrun
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanyourpc.ps1" -DryRun
echo.
pause
goto menu

:apply
echo.
echo Tip: For disabling Windows Services, System Tasks, or Power/HKLM Tweaks,
echo      right-click CleanYourPC.bat and choose "Run as administrator".
echo      (User Store apps, Startup items, and User UI/Privacy tweaks work without Admin.)
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanyourpc.ps1"
echo.
pause
goto menu

:deep
echo.
echo Deep Discovery checks known catalog bloat AND surfaces other non-system
echo Store apps and Startup items installed on this PC (still shielding protected items).
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanyourpc.ps1" -IncludeUnknown
echo.
pause
goto menu

:audit
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\audit.ps1" -SaveSnapshot
echo.
pause
goto menu

:restore
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\restore.ps1" -ListBackups
echo.
echo   [1] Restore LATEST backup only
echo   [2] Restore ALL backups (full rollback to Day 0)
echo   [3] Back to main menu
echo.
set /p rchoice=Choose restore option (1-3): 
if "%rchoice%"=="1" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\restore.ps1"
if "%rchoice%"=="2" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\restore.ps1" -RestoreAll
echo.
pause
goto menu

:helpguide
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanyourpc.ps1" -HelpGuide
echo.
pause
goto menu

:end
endlocal
exit /b 0

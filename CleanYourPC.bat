@echo off
setlocal
set /p CYP_VER=<"%~dp0VERSION"
title CleanYourPC v%CYP_VER% - Offline Interactive Windows 10/11 Optimizer
cd /d "%~dp0"

:menu
cls
echo ========================================================================
echo   CleanYourPC v%CYP_VER%  ^|  100%% Offline  ^|  Win 10 ^& 11  ^|  Any PC Brand
echo   Every change is opt-in, backed up, and reversible. Use at own risk.
echo ========================================================================
echo.
echo   [1] Interactive 1-by-1 Preview (Dry-Run - changes NOTHING)
echo   [2] Interactive 1-by-1 Clean ^& Tune (Auto-Backup + Apply selected)
echo   [3] Deep Discovery Mode (Also review uncataloged Store apps ^& Startup)
echo   [4] Read-Only PC Audit ^& Hidden Performance Traps Report
echo   [5] Restore From Backup (Latest or All Sessions)
echo   [6] CPU Boost Mode Switcher (Cool ^& Quiet / Balanced / Max Turbo)
echo   [7] Safe Storage Cleanup (Preview / Clear %%TEMP%% ^& Windows Cache)
echo   [H] Beginner's Guide ^& Plain-English Glossary (Offline Help)
echo   [8] Exit
echo.
echo   Tip: During review, press [I] on any item for a plain-English Info Card!
echo.
set /p choice=Choose an option (1-8, or H): 

if "%choice%"=="1" goto dryrun
if "%choice%"=="2" goto apply
if "%choice%"=="3" goto deep
if "%choice%"=="4" goto audit
if "%choice%"=="5" goto restore
if "%choice%"=="6" goto cpuboost
if "%choice%"=="7" goto storage
if /I "%choice%"=="H" goto helpguide
if "%choice%"=="8" goto end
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

:cpuboost
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cpu-boost.ps1" -Mode Status
echo.
echo   [1] Set AC Boost -> Efficient Aggressive (Recommended: cooler fans, strong boost)
echo   [2] Set AC Boost -> Disabled (Coolest ^& quietest for thermal-limited laptops)
echo   [3] Set AC Boost -> Aggressive (Stock Windows default / max turbo)
echo   [4] Back to main menu
echo.
set /p bchoice=Choose CPU boost option (1-4): 
if "%bchoice%"=="1" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cpu-boost.ps1" -Mode EfficientAggressive
if "%bchoice%"=="2" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cpu-boost.ps1" -Mode Disabled
if "%bchoice%"=="3" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cpu-boost.ps1" -Mode Aggressive
echo.
pause
goto menu

:storage
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanup-storage.ps1" -DryRun
echo.
echo   [1] Clear User %%TEMP%% (and Windows\Temp if Admin)
echo   [2] Clear Temp + Official DISM Component Cleanup (requires Admin)
echo   [3] Back to main menu
echo.
set /p schoice=Choose storage cleanup option (1-3): 
if "%schoice%"=="1" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanup-storage.ps1"
if "%schoice%"=="2" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\cleanup-storage.ps1" -IncludeDism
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

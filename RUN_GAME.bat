@echo off
rem Double-click to play. Needs DOSBox (dosbox.com).
cd /d "%~dp0"
for /d %%D in ("%ProgramFiles(x86)%\DOSBox*" "%ProgramFiles%\DOSBox*") do (
  if exist "%%~D\dosbox.exe" (
    start "" "%%~D\dosbox.exe" -conf topgun.conf
    exit /b
  )
)
echo DOSBox was not found. Install it from www.dosbox.com and try again.
pause

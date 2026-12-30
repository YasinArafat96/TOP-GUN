@echo off
rem ==== Compile TOPGUN.ASM with JWasm (under 1 second), then start the game ====
cd /d "%~dp0"
set "JW="
for /r %%F in (jwasm.exe) do if exist "%%F" set "JW=%%F"
if not defined JW goto nojwasm

rem TOPGUN.ASM is not changed. This small file only adds the lines JWasm needs.
> _build.asm echo .model tiny
>> _build.asm echo option noscoped
>> _build.asm echo .8086
>> _build.asm echo .code
>> _build.asm echo include TOPGUN.ASM

if exist TOPGUN.NEW del TOPGUN.NEW
"%JW%" -nologo -bin -FoTOPGUN.NEW _build.asm
if errorlevel 1 goto failed
if not exist TOPGUN.NEW goto failed

move /y TOPGUN.NEW TOPGUN.COM >nul
if errorlevel 1 goto failed
del _build.asm
if exist _build.err del _build.err
echo.
echo BUILD OK - starting the game...
call RUN_GAME.bat
exit /b 0

:failed
echo.
echo BUILD FAILED. Look above for:  TOPGUN.ASM(line number) : Error
echo Go to that line, fix it, save, and run BUILD.bat again.
echo The old TOPGUN.COM is still there and still works.
pause
exit /b 1

:nojwasm
echo jwasm.exe was not found.
echo Put jwasm.exe in this folder:
echo %~dp0
pause
exit /b 1

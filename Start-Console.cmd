@echo off
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if /I "%~1"=="-SmokeTest" goto smoke
"%PS%" -NoProfile -File "%~dp0Start-Migration.ps1"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo.
    echo La consola termino con un error. Revise el mensaje anterior.
    echo Si RemoteSigned bloquea un ZIP de confianza, desbloquee el ZIP antes de extraerlo.
    echo No cambie la politica de ejecucion ni use Bypass.
    pause
)
exit /b %RC%
:smoke
"%PS%" -NoProfile -NonInteractive -File "%~dp0Start-Migration.ps1" -Mode SelfTest
exit /b %ERRORLEVEL%

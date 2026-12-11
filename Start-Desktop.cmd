@echo off
setlocal
rem Launch native 64-bit Windows PowerShell without changing execution policy.
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if /I "%~1"=="-SmokeTest" goto smoke
echo DMS XProtect Migration Manager - iniciando...
"%PS%" -NoProfile -STA -File "%~dp0Start-Desktop.ps1"
set "RC=%ERRORLEVEL%"
if "%RC%"=="0" exit /b 0
echo.
echo No se pudo abrir la aplicacion. Codigo: %RC%
echo.
echo Politicas de ejecucion de PowerShell:
"%PS%" -NoProfile -NonInteractive -Command "Get-ExecutionPolicy -List | Format-Table -AutoSize"
echo.
echo Si RemoteSigned bloquea un ZIP de confianza, desbloquee el ZIP antes de extraerlo.
echo No cambie la politica de ejecucion ni use Bypass.
echo Capture el error anterior y las politicas para el soporte tecnico.
pause
exit /b %RC%
:smoke
"%PS%" -NoProfile -NonInteractive -STA -File "%~dp0Start-Desktop.ps1" -SmokeTest
exit /b %ERRORLEVEL%

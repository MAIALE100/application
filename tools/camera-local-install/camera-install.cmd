@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Camera.ps1" %*
set "CAMERA_INSTALL_EXIT=%ERRORLEVEL%"
if not "%CAMERA_INSTALL_EXIT%"=="0" echo Camera installation did not complete. Read the error above.
echo.
pause
exit /b %CAMERA_INSTALL_EXIT%

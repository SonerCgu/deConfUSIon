@echo off
setlocal
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" (
  py -3 -m venv .venv
  if errorlevel 1 goto failed
)
if not exist ".venv\studio-pptx-ready" (
  ".venv\Scripts\python.exe" -m pip install -r requirements.txt
  if errorlevel 1 goto failed
  type nul > ".venv\studio-pptx-ready"
)
".venv\Scripts\python.exe" -m depyconfusion %*
if errorlevel 1 goto failed
exit /b 0
:failed
echo Studio could not start. See the message above.
pause
exit /b 1

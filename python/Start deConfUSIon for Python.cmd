@echo off
setlocal
if not defined PYTHONPYCACHEPREFIX if defined LOCALAPPDATA set "PYTHONPYCACHEPREFIX=%LOCALAPPDATA%\deConfUSIon\Python\bytecode"
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" (
  where py >nul 2>nul
  if errorlevel 1 (
    python -m venv .venv
  ) else (
    py -3 -m venv .venv
  )
  if errorlevel 1 goto failed
)
".venv\Scripts\python.exe" -c "import tkinter, sys; sys.exit(sys.version_info < (3, 9))"
if errorlevel 1 goto requirements
if not exist ".venv\studio-requirements.txt" goto install
fc /b requirements.txt ".venv\studio-requirements.txt" >nul
if not errorlevel 1 goto launch
:install
".venv\Scripts\python.exe" -m pip install -r requirements.txt
if errorlevel 1 goto failed
copy /y requirements.txt ".venv\studio-requirements.txt" >nul
if errorlevel 1 goto failed
:launch
".venv\Scripts\python.exe" -m depyconfusion %*
if errorlevel 1 goto failed
exit /b 0
:requirements
echo Studio requires desktop Python 3.9 or newer with Tk.
:failed
echo Studio could not start. See the message above.
pause
exit /b 1

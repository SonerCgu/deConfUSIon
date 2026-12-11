@echo off
setlocal
if not defined PYTHONPYCACHEPREFIX if defined LOCALAPPDATA set "PYTHONPYCACHEPREFIX=%LOCALAPPDATA%\deConfUSIon\Python\bytecode"
cd /d "%~dp0"
set "studio_python=.venv\Scripts\python.exe"
if exist "%studio_python%" (
  "%studio_python%" -c "import sys; sys.exit(sys.version_info < (3, 9))" >nul 2>&1
  if not errorlevel 1 goto check
)
echo Preparing the local Python environment...
where py >nul 2>&1
if not errorlevel 1 (
  py -3 -c "import tkinter, sys; sys.exit(sys.version_info < (3, 9))" >nul 2>&1
  if not errorlevel 1 (
    py -3 -m venv .venv
    if not errorlevel 1 goto check
  )
)
python -c "import tkinter, sys; sys.exit(sys.version_info < (3, 9))"
if errorlevel 1 goto requirements
python -m venv .venv
if errorlevel 1 goto failed
:check
"%studio_python%" -c "import tkinter"
if errorlevel 1 goto requirements
if not exist ".venv\studio-requirements.txt" goto install
fc /b requirements.txt ".venv\studio-requirements.txt" >nul
if errorlevel 1 goto install
"%studio_python%" -c "import importlib.util,sys; sys.exit(any(importlib.util.find_spec(m) is None for m in 'numpy scipy matplotlib sklearn skimage pandas statsmodels h5py nibabel SimpleITK PIL imageio_ffmpeg pptx'.split()))"
if not errorlevel 1 goto launch
:install
echo Installing Python dependencies. The first launch can take a few minutes.
"%studio_python%" -m pip install --disable-pip-version-check --no-compile -r requirements.txt
if errorlevel 1 goto failed
copy /y requirements.txt ".venv\studio-requirements.txt" >nul
if errorlevel 1 goto failed
:launch
"%studio_python%" -m depyconfusion %*
if errorlevel 1 goto failed
exit /b 0
:requirements
echo Studio requires desktop Python 3.9 or newer with Tk.
:failed
echo Studio could not start. See the message above.
pause
exit /b 1

@echo off
rem Runs the app from source (needs Python with PySide6: python -m pip install -r requirements.txt).
cd /d "%~dp0"
python -m idiot_suite %*
if errorlevel 1 pause

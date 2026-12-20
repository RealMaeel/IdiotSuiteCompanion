@echo off
rem Builds the companion on this PC:
rem   dist\IdiotSuiteCompanion\IdiotSuiteCompanion.exe           (portable folder)
rem   dist\IdiotSuiteCompanion-Setup-<version>.exe                (installer, if Inno Setup 6 is installed)
cd /d "%~dp0"
python -m pip install -r requirements.txt pyinstaller || goto :fail
python -m PyInstaller --noconfirm IdiotSuiteCompanion.spec || goto :fail
for /f "tokens=2 delims==" %%v in ('findstr /b "VERSION" idiot_suite\__init__.py') do set VER=%%~v
set VER=%VER: =%
set VER=%VER:"=%
set ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe
if exist "%ISCC%" (
    "%ISCC%" /Q /DAppVersion=%VER% installer\IdiotSuiteCompanion.iss || goto :fail
    echo Installer: %~dp0dist\IdiotSuiteCompanion-Setup-%VER%.exe
) else (
    echo Inno Setup 6 isn't installed, so no installer was made. The portable app is ready.
)
echo.
echo Built: %~dp0dist\IdiotSuiteCompanion\IdiotSuiteCompanion.exe
pause
exit /b 0
:fail
echo.
echo Build failed. See the messages above.
pause
exit /b 1

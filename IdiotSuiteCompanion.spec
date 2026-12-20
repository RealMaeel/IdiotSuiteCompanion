# PyInstaller build: one folder (starts faster and trips antivirus less often than one-file builds).
#   pyinstaller IdiotSuiteCompanion.spec
# Output: dist\IdiotSuiteCompanion\IdiotSuiteCompanion.exe

a = Analysis(
    ["run_companion.py"],
    pathex=["."],
    datas=[("addons", "addons")],  # the Idiot Suite addons the companion installs
    hiddenimports=["PySide6.QtNetwork"],
    excludes=["tkinter", "PySide6.QtWebEngineCore", "PySide6.QtWebEngineWidgets", "PySide6.Qt3DCore",
              "PySide6.QtQuick", "PySide6.QtQml", "PySide6.QtMultimedia", "PySide6.QtCharts"],
    noarchive=False,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="IdiotSuiteCompanion",
    console=False,
    upx=False,
)
coll = COLLECT(exe, a.binaries, a.datas, name="IdiotSuiteCompanion", upx=False)

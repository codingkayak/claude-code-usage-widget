@echo off
rem Stale lock files left behind by a force-killed process are cleaned up
rem automatically by acquire_single_instance_lock() in tray_widget.py itself,
rem so this script doesn't need to touch them.

echo Stopping running widget instances...
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='pythonw.exe'\" | Where-Object { $_.CommandLine -like '*tray_widget.py*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"

echo Starting widgets...
for %%f in ("%~dp0run_*.bat") do call "%%f"

echo Done.

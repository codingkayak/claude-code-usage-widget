@echo off
set CLAUDE_CONFIG_DIR=%USERPROFILE%\.claude-personal
set CLAUDE_USAGE_WIDGET_LABEL=Personal
start "" pythonw "%~dp0tray_widget.py"

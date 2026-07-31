@echo off
set CLAUDE_CONFIG_DIR=%USERPROFILE%\.claude-work
set CLAUDE_USAGE_WIDGET_LABEL=Work
set CLAUDE_USAGE_WIDGET_COLOR=#8B5CF6
start "" pythonw "%~dp0tray_widget.py"

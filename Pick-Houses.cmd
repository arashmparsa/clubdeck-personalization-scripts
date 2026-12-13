@echo off
rem Opens the house picker window (tick the houses to stay in).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\choose-houses-gui.ps1"
pause

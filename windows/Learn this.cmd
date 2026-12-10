@echo off
rem Starts Learn this in the tray, with no console window.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "%~dp0LearnThis.ps1" %*

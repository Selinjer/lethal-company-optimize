@echo off
chcp 65001 >nul
title Lethal Company - optimization mods
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0LC-Optimize.ps1" %*
echo.
pause

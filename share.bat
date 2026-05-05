@echo off
rem Lance un serveur local + un tunnel Cloudflare pour partager la page
rem Genere une URL publique du type https://xxx.trycloudflare.com
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0share.ps1"
echo.
pause

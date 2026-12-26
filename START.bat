@echo off
rem Opens the menu that exports the data of your own LEGO Racers 2 and starts the game.
rem Needs nothing installed: Node.js is put into tools\portable (official download, checksum verified).
setlocal
chcp 65001 >nul
cd /d "%~dp0"
set "NODE=tools\portable\node\node.exe"
set "ZIP=tools\portable\node.zip"
set "NAME=node-v24.20.0-win-x64"
set "SUM=6cac9ffbca8f6a47091e4b5c772e0606049c3871cb67d900c0cedde630e545ba"
if exist "%NODE%" goto run
if not exist tools\portable mkdir tools\portable
echo Node.js wird geladen / downloading Node.js (35 MB) ...
"%SystemRoot%\System32\curl.exe" -fL -o "%ZIP%" "https://nodejs.org/dist/v24.20.0/%NAME%.zip" || goto fail
"%SystemRoot%\System32\certutil.exe" -hashfile "%ZIP%" SHA256 | "%SystemRoot%\System32\find.exe" /i "%SUM%" >nul || goto fail
"%SystemRoot%\System32\tar.exe" -xf "%ZIP%" -C tools\portable || goto fail
ren "tools\portable\%NAME%" node || goto fail
del "%ZIP%"
:run
"%NODE%" tools\extract\extract.mjs %*
exit /b %errorlevel%
:fail
if exist "%ZIP%" del "%ZIP%"
echo.
echo Download oder Pruefung fehlgeschlagen. / Download or verification failed.
pause
exit /b 1

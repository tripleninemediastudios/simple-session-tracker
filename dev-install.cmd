@echo off
rem Copies the working copy into the game's AddOns folder for testing. Then /reload in game.
set "DEST=C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\SimpleSessionTracker"
if not exist "%DEST%" mkdir "%DEST%"
copy /Y "%~dp0SimpleSessionTracker.toc" "%DEST%\" >nul
copy /Y "%~dp0SimpleSessionTracker.lua" "%DEST%\" >nul
copy /Y "%~dp0Profit.lua" "%DEST%\" >nul
copy /Y "%~dp0Limits.lua" "%DEST%\" >nul
copy /Y "%~dp0Reminders.lua" "%DEST%\" >nul
copy /Y "%~dp0Group.lua" "%DEST%\" >nul
copy /Y "%~dp0Search.lua" "%DEST%\" >nul
copy /Y "%~dp0FlightTimes.lua" "%DEST%\" >nul
copy /Y "%~dp0ShipTimes.lua" "%DEST%\" >nul
copy /Y "%~dp0BossData.lua" "%DEST%\" >nul
copy /Y "%~dp0icon.tga" "%DEST%\" >nul
echo Installed to %DEST%. Type /reload in game (restart the game when a new file was added).

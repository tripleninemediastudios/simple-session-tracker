# Copies the working copy into the game's AddOns folder for testing. Then /reload in game.
$dest = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\SimpleSessionTracker"
New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item "$PSScriptRoot\SimpleSessionTracker.toc", "$PSScriptRoot\SimpleSessionTracker.lua", "$PSScriptRoot\icon.tga" $dest -Force
Write-Host "Installed to $dest. Type /reload in game."

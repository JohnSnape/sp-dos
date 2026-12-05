# SP-DOS - build.ps1
# Assemble SP-DOS into build\esp\EFI\BOOT\BOOTX64.EFI.
#
#   powershell -ExecutionPolicy Bypass -File tools\build.ps1

. "$PSScriptRoot\common.ps1"

$efi = Invoke-SpBuild
Write-Host "Built $efi"

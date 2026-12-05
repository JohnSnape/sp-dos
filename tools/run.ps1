# SP-DOS - run.ps1
# Build SP-DOS and start it in QEMU, in a window.
#
#   powershell -ExecutionPolicy Bypass -File tools\run.ps1
#
# The serial port is shown in this console too, which is handy for seeing
# firmware messages. Close the QEMU window to stop.

. "$PSScriptRoot\common.ps1"

Invoke-SpBuild | Out-Null
$qemu = Get-SpQemu
$qemuArgs = Get-SpQemuArgs -Serial 'stdio'
& $qemu @qemuArgs

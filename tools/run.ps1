# SP-DOS - run.ps1
# Build SP-DOS and start it in QEMU, in a window.
#
#   powershell -ExecutionPolicy Bypass -File tools\run.ps1
#
# The serial port is shown in this console too, which is handy for seeing
# firmware messages. Close the QEMU window to stop.
#
# Chapter 25:
#   -Usb         start from a USB stick image instead (made by mkusb.ps1 as
#                build\usb.img), to try the image before writing it to a
#                real stick
#   -SecureBoot  use the firmware build that offers Secure Boot

param([switch]$Usb, [switch]$SecureBoot)
. "$PSScriptRoot\common.ps1"

Invoke-SpBuild | Out-Null
$image = ''
if ($Usb) {
    $image = Join-Path $SpBuild 'usb.img'
    & (Join-Path $PSScriptRoot 'mkusb.ps1') -Image $image -NoBuild | Out-Null
}
$qemu = Get-SpQemu
$qemuArgs = Get-SpQemuArgs -Serial 'stdio' -BootImage $image -SecureBoot:$SecureBoot
& $qemu @qemuArgs

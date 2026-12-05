# SP-DOS - mkusb.ps1
# Chapter 25: put SP-DOS on a USB stick, to start a real PC from.
#
# Two ways:
#
#   powershell -ExecutionPolicy Bypass -File tools\mkusb.ps1 -Image sp-dos-usb.img
#
#     Builds SP-DOS and makes a disk image: a GPT with one EFI system
#     partition, FAT32, named SYSTEM, holding EFI\BOOT\BOOTX64.EFI and the
#     folders SPDOS, DOCS (the manuals), EXAMPLES (small programs) and SRC
#     (SP-DOS's source, with the files that programs include). Write the image to a stick with a
#     disk-image writer (Rufus, balenaEtcher, or dd on Linux). This replaces
#     everything on the stick.
#
#   powershell -ExecutionPolicy Bypass -File tools\mkusb.ps1 -Drive E:
#
#     Copies SP-DOS onto a stick that's already formatted FAT32, keeping
#     whatever else is on it. Only the folders EFI\BOOT, SPDOS, DOCS,
#     EXAMPLES and SRC are written. Keep your own work out of those: files
#     with the same names are replaced, except in EXAMPLES, where a file you
#     have changed is kept. It refuses anything that isn't a FAT USB drive, and
#     a stick that already starts another system (unless -Force).
#
# -SizeMB sets the image's size (64 MB unless you say; FAT32 needs 34 at
# least). -Label sets its volume name (SYSTEM unless you say); SP-DOS shows
# the stick as /SYSTEM/. -NoBuild uses build\esp as it is.

param(
    [string]$Image = '',
    [string]$Drive = '',
    [ValidateRange(34, 1024)] [int]$SizeMB = 64,
    [string]$Label = 'SYSTEM',
    [switch]$Force,
    [switch]$NoBuild
)
. "$PSScriptRoot\common.ps1"

if ([bool]$Image -eq [bool]$Drive) { throw 'Give either -Image file or -Drive E: (one of the two).' }
if ($Label -notmatch '^[A-Za-z0-9_-]{1,11}$') { throw 'A volume name is 1 to 11 letters, digits, - or _.' }

if (-not $NoBuild) { Invoke-SpBuild | Out-Null }
$efi = Join-Path $SpEsp 'EFI\BOOT\BOOTX64.EFI'
if (-not (Test-Path $efi)) { throw "There's no $efi yet; build SP-DOS first." }

$srcDisk = Join-Path $SpBuild 'srcdisk'
if (-not (Test-Path $srcDisk)) { throw "There's no $srcDisk yet; build SP-DOS first." }

# --- An image file -----------------------------------------------------------
if ($Image) {
    # The boot disk's folders and the source, side by side in one folder.
    $stick = Join-Path $SpBuild 'stick'
    if (Test-Path $stick) { Remove-Item $stick -Recurse -Force }
    Copy-Item $SpEsp $stick -Recurse
    Copy-Item $srcDisk (Join-Path $stick 'SRC') -Recurse
    & (Join-Path $PSScriptRoot 'mkfat.ps1') -Path $Image -Label $Label -SizeMB $SizeMB -Fat 32 -Esp -From $stick
    Write-Host ''
    Write-Host "Write $Image to a USB stick with a disk-image writer (Rufus in DD mode,"
    Write-Host 'balenaEtcher, or dd on Linux). Everything on the stick is replaced.'
    return
}

# --- A stick that's already formatted ----------------------------------------
$letter = $Drive.TrimEnd('\', ':')
if ($letter -notmatch '^[A-Za-z]$') { throw "Give the stick's drive letter, such as -Drive E:." }
$letter = $letter.ToUpper()
if ("$($letter):" -eq $env:SystemDrive) { throw "$($letter): is the drive Windows runs from." }

$vol = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
if (-not $vol) { throw "There's no drive $($letter):." }
$part = Get-Partition -DriveLetter $letter -ErrorAction SilentlyContinue
$disk = if ($part) { Get-Disk -Number $part.DiskNumber } else { $null }

# A USB drive: Windows calls a stick "Removable", but many USB hard disks
# and fast sticks call themselves "Fixed", so the bus decides too.
$usb = ($vol.DriveType -eq 'Removable') -or ($disk -and $disk.BusType -eq 'USB')
if (-not $usb) { throw "$($letter): isn't a USB drive (it's $($vol.DriveType), on $($disk.BusType)). SP-DOS is only copied onto USB drives." }
if ($disk -and ($disk.IsBoot -or $disk.IsSystem)) { throw "$($letter): is on the disk Windows starts from." }

# UEFI firmware reads FAT, so the stick must be FAT32 (or FAT16).
if ($vol.FileSystem -notin @('FAT32', 'FAT')) {
    throw "$($letter): is $($vol.FileSystem). Format it as FAT32 first (File Explorer: right-click the drive, Format, File system FAT32), then run this again."
}

# Already starting something else? Then its BOOTX64.EFI would be replaced.
$theirs = "$($letter):\EFI\BOOT\BOOTX64.EFI"
if ((Test-Path $theirs) -and -not $Force) {
    $same = (Get-FileHash $theirs).Hash -eq (Get-FileHash $efi).Hash
    $ours = Test-Path "$($letter):\SPDOS\COMMAND.SPX"
    if (-not $same -and -not $ours) {
        throw "$($letter): already starts another system ($theirs). Use -Force to replace it with SP-DOS."
    }
}

# Room enough?
$need = (Get-ChildItem $SpEsp, $srcDisk -Recurse -File | Measure-Object Length -Sum).Sum
if ($vol.SizeRemaining -lt $need + 1MB) { throw "$($letter): has $([math]::Round($vol.SizeRemaining / 1KB)) KB free; SP-DOS needs about $([math]::Ceiling($need / 1KB)) KB." }

foreach ($f in @('EFI\BOOT', 'SPDOS', 'DOCS')) {
    New-Item -ItemType Directory -Force "$($letter):\$f" | Out-Null
    Copy-Item (Join-Path $SpEsp "$f\*") "$($letter):\$f" -Recurse -Force
}
# The examples are there to be changed, so one that's different is kept.
New-Item -ItemType Directory -Force "$($letter):\EXAMPLES" | Out-Null
foreach ($f in Get-ChildItem (Join-Path $SpEsp 'EXAMPLES') -File -Recurse) {
    $there = "$($letter):" + $f.FullName.Substring($SpEsp.Length)
    New-Item -ItemType Directory -Force (Split-Path $there) | Out-Null
    if ((Test-Path $there) -and (Get-FileHash $there).Hash -ne (Get-FileHash $f.FullName).Hash) {
        Write-Host "Kept the $($f.Name) that was on the stick. Delete it there to get the new one."
    } else { Copy-Item $f.FullName $there -Force }
}
New-Item -ItemType Directory -Force "$($letter):\SRC" | Out-Null
Copy-Item "$srcDisk\*" "$($letter):\SRC" -Recurse -Force
Write-Host "SP-DOS is on $($letter): ($([math]::Ceiling($need / 1KB)) KB)."
$name = $vol.FileSystemLabel
if (-not $name) {
    Write-Host 'The stick has no volume name, so SP-DOS will call it /UNNAMED.1/.'
} elseif ($name.ToUpper() -ne $Label.ToUpper()) {
    Write-Host "Its volume name is $name, so SP-DOS will call it /$($name.ToUpper())/. (Rename the drive $Label in File Explorer for the usual name.)"
}
Write-Host 'Eject the stick in Windows before you pull it out.'

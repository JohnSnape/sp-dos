# SP-DOS - mkfat.ps1
# Make a blank FAT16 disk image: a file that QEMU can use as a writable
# disk, with a volume label of your choice.
#
#   powershell -ExecutionPolicy Bypass -File tools\mkfat.ps1 -Path data.img -Label DATADISK
#
# The image is a "superfloppy": one FAT16 file system filling the whole
# disk, with no partition table. It is 16 MB unless -SizeMB says otherwise
# (FAT16 needs at least 4,085 clusters, so 9 MB is the smallest here).

param(
    [Parameter(Mandatory)] [string]$Path,
    [string]$Label = '',
    [ValidateRange(9, 1024)] [int]$SizeMB = 16
)
$ErrorActionPreference = 'Stop'

$bps        = 512                       # bytes per sector
$total      = $SizeMB * 2048            # sectors (1 MB = 2048 sectors)
$spc        = if ($SizeMB -le 128) { 4 } elseif ($SizeMB -le 256) { 8 } elseif ($SizeMB -le 512) { 16 } else { 32 }
$reserved   = 1
$fats       = 2
$rootEnts   = 512
$rootSecs   = $rootEnts * 32 / $bps

# Sectors per FAT: enough 2-byte entries for every cluster (plus 2).
$fatSecs = 1
while ($true) {
    $data = $total - $reserved - $rootSecs - $fats * $fatSecs
    $clusters = [math]::Floor($data / $spc)
    $need = [math]::Ceiling(($clusters + 2) * 2 / $bps)
    if ($need -le $fatSecs) { break }
    $fatSecs = $need
}

$img = New-Object byte[] ($total * $bps)
function Put16([int]$at, [int]$v) { $img[$at] = $v -band 0xFF; $img[$at + 1] = ($v -shr 8) -band 0xFF }
function Put32([int]$at, [long]$v) { for ($i = 0; $i -lt 4; $i++) { $img[$at + $i] = ($v -shr (8 * $i)) -band 0xFF } }
function PutText([int]$at, [string]$s, [int]$len) {
    $b = [Text.Encoding]::ASCII.GetBytes($s.PadRight($len).Substring(0, $len)); [Array]::Copy($b, 0, $img, $at, $len)
}

# --- The boot sector and its BIOS Parameter Block ------------------------------
$img[0] = 0xEB; $img[1] = 0x3C; $img[2] = 0x90        # jump over the BPB
PutText 3 'SPDOS' 8                                    # who made it
Put16 11 $bps
$img[13] = $spc
Put16 14 $reserved
$img[16] = $fats
Put16 17 $rootEnts
if ($total -lt 65536) { Put16 19 $total } else { Put32 32 $total }
$img[21] = 0xF8                                        # a fixed disk
Put16 22 $fatSecs
Put16 24 32                                            # sectors per track
Put16 26 64                                            # heads
$img[36] = 0x80                                        # drive number
$img[38] = 0x29                                        # extended BPB follows
Put32 39 ([long](Get-Random -Maximum ([int]::MaxValue)))   # volume serial number
$lbl = if ($Label) { $Label.ToUpper() } else { 'NO NAME' }
PutText 43 $lbl 11
PutText 54 'FAT16' 8
$img[510] = 0x55; $img[511] = 0xAA                     # boot sector signature

# --- Both FATs: entries 0 and 1 are reserved ---------------------------------------
for ($f = 0; $f -lt $fats; $f++) {
    $at = ($reserved + $f * $fatSecs) * $bps
    Put16 $at 0xFFF8; Put16 ($at + 2) 0xFFFF
}

# --- The root folder: its first entry holds the volume label ---------------------
if ($Label) {
    $root = ($reserved + $fats * $fatSecs) * $bps
    PutText $root $Label.ToUpper() 11
    $img[$root + 11] = 0x08                            # attribute: volume label
}

[IO.File]::WriteAllBytes($Path, $img)
Write-Host ("Made {0}: {1} MB FAT16, {2} clusters of {3} bytes, label '{4}'" -f $Path, $SizeMB, $clusters, ($spc * $bps), $lbl)

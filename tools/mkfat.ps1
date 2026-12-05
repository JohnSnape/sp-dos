# SP-DOS - mkfat.ps1
# Make a blank FAT disk image: a file that QEMU can use as a writable disk,
# with a volume label of your choice.
#
#   powershell -ExecutionPolicy Bypass -File tools\mkfat.ps1 -Path data.img -Label DATADISK
#
# The image is a "superfloppy": one FAT16 file system filling the whole
# disk, with no partition table. It is 16 MB unless -SizeMB says otherwise.
#
# Chapter 22: -Mbr puts the file system in a partition, described by an
# MBR partition table in block 0; -Gpt does the same with a GUID Partition
# Table (a protective MBR, the GPT header in block 1, the entries from
# block 2, and the backup copies at the end of the disk). The partition
# starts at block 2048 (1 MB), as disk tools usually do.
#
# Chapter 23: -Fat 12 or -Fat 32 for the other two kinds. The kind follows
# from the number of clusters alone (under 4,085: FAT12; under 65,525:
# FAT16; more: FAT32), so the sizes are chosen to land in the right range:
# FAT12 uses 1-block clusters and needs 2 MB at most; FAT32 uses 1-block
# clusters too, and needs at least 34 MB.
#
# Chapter 24: -Blank makes a disk of nothing but zeros (no volume at all),
# for FORMAT to work on.

param(
    [Parameter(Mandatory)] [string]$Path,
    [string]$Label = '',
    [ValidateRange(1, 1024)] [int]$SizeMB = 16,
    [ValidateSet('12', '16', '32')] [string]$Fat = '16',
    [switch]$Mbr,
    [switch]$Gpt,
    [switch]$Blank
)
$ErrorActionPreference = 'Stop'

if ($Blank) {
    [IO.File]::WriteAllBytes($Path, (New-Object byte[] ($SizeMB * 1MB)))
    Write-Host ("Made {0}: {1} MB of zeros" -f $Path, $SizeMB)
    return
}

$bps        = 512                       # bytes per sector
$total      = $SizeMB * 2048            # sectors (1 MB = 2048 sectors)
$fats       = 2
switch ($Fat) {
    '12' { $spc = 1; $reserved = 1;  $rootEnts = 224; $entryBytes = 1.5
           if ($SizeMB -gt 2) { throw 'FAT12 here is 2 MB at most.' } }
    '16' { $spc = if ($SizeMB -le 128) { 4 } elseif ($SizeMB -le 256) { 8 } elseif ($SizeMB -le 512) { 16 } else { 32 }
           $reserved = 1; $rootEnts = 512; $entryBytes = 2
           if ($SizeMB -lt 9) { throw 'FAT16 here needs at least 9 MB.' } }
    '32' { $spc = 1; $reserved = 32; $rootEnts = 0; $entryBytes = 4
           if ($SizeMB -lt 34) { throw 'FAT32 here needs at least 34 MB.' } }
}
$rootSecs   = $rootEnts * 32 / $bps

# Sectors per FAT: enough entries for every cluster (plus the 2 reserved).
$fatSecs = 1
while ($true) {
    $data = $total - $reserved - $rootSecs - $fats * $fatSecs
    $clusters = [math]::Floor($data / $spc)
    $need = [math]::Ceiling(($clusters + 2) * $entryBytes / $bps)
    if ($need -le $fatSecs) { break }
    $fatSecs = $need
}
$isType = if ($clusters -lt 4085) { '12' } elseif ($clusters -lt 65525) { '16' } else { '32' }
if ($isType -ne $Fat) { throw "That size gives FAT$isType ($clusters clusters), not FAT$Fat." }

$img = New-Object byte[] ($total * $bps)
function Put16([int]$at, [int]$v) { $img[$at] = $v -band 0xFF; $img[$at + 1] = ($v -shr 8) -band 0xFF }
function Put32([int]$at, [long]$v) { for ($i = 0; $i -lt 4; $i++) { $img[$at + $i] = ($v -shr (8 * $i)) -band 0xFF } }
function PutText([int]$at, [string]$s, [int]$len) {
    $b = [Text.Encoding]::ASCII.GetBytes($s.PadRight($len).Substring(0, $len)); [Array]::Copy($b, 0, $img, $at, $len)
}

# --- The boot sector and its BIOS Parameter Block ------------------------------
$img[0] = 0xEB; $img[1] = if ($Fat -eq '32') { 0x58 } else { 0x3C }; $img[2] = 0x90   # jump over the BPB
PutText 3 'SPDOS' 8                                    # who made it
Put16 11 $bps
$img[13] = $spc
Put16 14 $reserved
$img[16] = $fats
Put16 17 $rootEnts
if ($total -lt 65536 -and $Fat -ne '32') { Put16 19 $total } else { Put32 32 $total }
if ($Mbr -or $Gpt) { Put32 28 2048 }                   # blocks before it ("hidden")
$img[21] = 0xF8                                        # a fixed disk
Put16 24 32                                            # sectors per track
Put16 26 64                                            # heads
$lbl = if ($Label) { $Label.ToUpper() } else { 'NO NAME' }
if ($Fat -eq '32') {
    Put32 36 $fatSecs                                  # blocks per FAT
    Put32 44 2                                         # the root folder: cluster 2
    Put16 48 1                                         # FSInfo block
    Put16 50 6                                         # a copy of block 0 here
    $img[64] = 0x80                                    # drive number
    $img[66] = 0x29                                    # extended BPB follows
    Put32 67 ([long](Get-Random -Maximum ([int]::MaxValue)))
    PutText 71 $lbl 11
    PutText 82 'FAT32' 8
} else {
    Put16 22 $fatSecs
    $img[36] = 0x80
    $img[38] = 0x29
    Put32 39 ([long](Get-Random -Maximum ([int]::MaxValue)))   # volume serial number
    PutText 43 $lbl 11
    PutText 54 ('FAT' + $Fat) 8
}
$img[510] = 0x55; $img[511] = 0xAA                     # boot sector signature

if ($Fat -eq '32') {
    # FSInfo (block 1): "free clusters unknown", and a copy of 0-1 at 6-7.
    Put32 512 0x41615252; Put32 (512 + 484) 0x61417272
    Put32 (512 + 488) 4294967295; Put32 (512 + 492) 4294967295
    $img[512 + 510] = 0x55; $img[512 + 511] = 0xAA
    [Array]::Copy($img, 0, $img, 6 * $bps, 2 * $bps)
}

# --- Every FAT: entries 0 and 1 are reserved (and, on FAT32, 2 is the root) --
for ($f = 0; $f -lt $fats; $f++) {
    $at = ($reserved + $f * $fatSecs) * $bps
    switch ($Fat) {
        '12' { $img[$at] = 0xF8; $img[$at + 1] = 0xFF; $img[$at + 2] = 0xFF }
        '16' { Put16 $at 0xFFF8; Put16 ($at + 2) 0xFFFF }
        '32' { Put32 $at 0x0FFFFFF8; Put32 ($at + 4) 0x0FFFFFFF; Put32 ($at + 8) 0x0FFFFFFF }
    }
}

# --- The root folder: its first entry holds the volume label ---------------------
if ($Label) {
    $root = ($reserved + $fats * $fatSecs) * $bps      # (FAT32: cluster 2 starts here)
    PutText $root $Label.ToUpper() 11
    $img[$root + 11] = 0x08                            # attribute: volume label
}

$kind = 'no partition table'
if ($Mbr -or $Gpt) {
    # The whole disk: 1 MB in front of the partition, and (for GPT) 33
    # blocks after it for the backup table.
    $start = 2048
    $tail  = if ($Gpt) { 33 } else { 0 }
    $disk  = New-Object byte[] (($start + $total + $tail) * $bps)
    [Array]::Copy($img, 0, $disk, $start * $bps, $img.Length)
    $fs = $img
    $img = $disk
    $blocks = $start + $total + $tail

    # CRC-32 (the one ZIP files use), worked out in 64-bit numbers.
    # (PowerShell reads 0xFFFFFFFF as -1, so the constants are in decimal.)
    function Crc32([byte[]]$b, [int]$at, [int]$len) {
        [long]$crc = 4294967295
        for ($i = $at; $i -lt $at + $len; $i++) {
            $crc = $crc -bxor $b[$i]
            for ($k = 0; $k -lt 8; $k++) {
                if ($crc -band 1) { $crc = ($crc -shr 1) -bxor 3988292384 } else { $crc = $crc -shr 1 }
            }
        }
        return ($crc -bxor 4294967295)
    }
    function Put64([int]$at, [long]$v) { for ($i = 0; $i -lt 8; $i++) { $img[$at + $i] = ($v -shr (8 * $i)) -band 0xFF } }
    function PutGuid([int]$at, [string]$g) {
        $b = ([Guid]$g).ToByteArray(); [Array]::Copy($b, 0, $img, $at, 16)
    }

    # Block 0: the MBR. One entry, at offset 446.
    $e = 446
    if ($Gpt) {
        $img[$e + 4] = 0xEE                            # a protective MBR:
        Put32 ($e + 8) 1                               # "the whole disk is GPT"
        Put32 ($e + 12) ([math]::Min([long]($blocks - 1), [long]4294967295))
    } else {
        $img[$e] = 0x80                                # (bootable flag)
        $img[$e + 4] = 0x06                            # FAT16
        Put32 ($e + 8) $start
        Put32 ($e + 12) $total
    }
    $img[510] = 0x55; $img[511] = 0xAA
    $kind = 'an MBR partition table'

    if ($Gpt) {
        # The entries: 128 of 128 bytes, in blocks 2-33; only the first used.
        $ent = 2 * $bps
        PutGuid $ent 'EBD0A0A2-B9E5-4433-87C0-68B6B72699C7'        # Basic data
        PutGuid ($ent + 16) ([Guid]::NewGuid().ToString())
        Put64 ($ent + 32) $start
        Put64 ($ent + 40) ($start + $total - 1)
        $name = [Text.Encoding]::Unicode.GetBytes('SP-DOS DATA')
        [Array]::Copy($name, 0, $img, $ent + 56, $name.Length)
        $entCrc = Crc32 $img $ent (128 * 128)
        # The backup entries, just before the last block.
        [Array]::Copy($img, $ent, $img, ($blocks - 33) * $bps, 128 * 128)
        $diskGuid = [Guid]::NewGuid().ToString()
        foreach ($h in @(@{ At = 1; Other = $blocks - 1; Entries = 2 },
                         @{ At = $blocks - 1; Other = 1; Entries = $blocks - 33 })) {
            $o = $h.At * $bps
            PutText $o 'EFI PART' 8
            Put32 ($o + 8) 0x00010000                  # version 1.0
            Put32 ($o + 12) 92                         # header size
            Put64 ($o + 24) $h.At                      # this header's block
            Put64 ($o + 32) $h.Other                   # the other copy's
            Put64 ($o + 40) 34                         # first usable block
            Put64 ($o + 48) ($blocks - 34)             # last usable block
            PutGuid ($o + 56) $diskGuid
            Put64 ($o + 72) $h.Entries                 # where the entries are
            Put32 ($o + 80) 128                        # how many
            Put32 ($o + 84) 128                        # each one's size
            Put32 ($o + 88) $entCrc
            Put32 ($o + 16) (Crc32 $img $o 92)         # (with this field 0)
        }
        $kind = 'a GPT'
    }
}

[IO.File]::WriteAllBytes($Path, $img)
Write-Host ("Made {0}: {1} MB FAT{6}, {2} clusters of {3} bytes, label '{4}', {5}" -f $Path, $SizeMB, $clusters, ($spc * $bps), $lbl, $kind, $Fat)

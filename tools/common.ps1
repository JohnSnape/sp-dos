# SP-DOS - common.ps1
# Shared helpers for build.ps1, run.ps1 and the tests: finding FASM and
# QEMU, building SP-DOS, and putting together QEMU's command line.
#
# Load it with:  . "$PSScriptRoot\common.ps1"

$ErrorActionPreference = 'Stop'

# The repository's top folder (this file lives in <repo>\tools).
$SpRoot  = Split-Path -Parent $PSScriptRoot
$SpBuild = Join-Path $SpRoot 'build'
$SpEsp   = Join-Path $SpBuild 'esp'          # becomes the boot disk

# Find a program. Order: the environment variable named in $EnvName,
# then the PATH, then a list of usual install locations.
function Find-SpTool {
    param([string]$EnvName, [string]$ExeName, [string[]]$Candidates, [string]$Help)

    $fromEnv = [Environment]::GetEnvironmentVariable($EnvName)
    if ($fromEnv) {
        if (Test-Path $fromEnv) { return (Resolve-Path $fromEnv).Path }
        throw "$EnvName is set to '$fromEnv', but that file does not exist."
    }
    $onPath = Get-Command $ExeName -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }
    foreach ($c in $Candidates) {
        if ($c -and (Test-Path $c)) { return (Resolve-Path $c).Path }
    }
    throw "Can't find $ExeName. $Help"
}

function Get-SpFasm {
    Find-SpTool -EnvName 'FASM' -ExeName 'fasm.exe' `
        -Candidates @('C:\fasm\FASM.EXE', 'D:\fasm\FASM.EXE') `
        -Help 'Install FASM from https://flatassembler.net/, then add its folder to PATH or set the FASM environment variable to the full path of FASM.EXE.'
}

function Get-SpQemu {
    Find-SpTool -EnvName 'QEMU' -ExeName 'qemu-system-x86_64.exe' `
        -Candidates @((Join-Path $env:ProgramFiles 'qemu\qemu-system-x86_64.exe')) `
        -Help 'Install QEMU from https://www.qemu.org/download/, then add its folder to PATH or set the QEMU environment variable to the full path of qemu-system-x86_64.exe.'
}

# QEMU splits its options at commas, so a comma inside a file name must be
# written twice.
function ConvertTo-SpQemuPath([string]$Path) { $Path -replace ',', ',,' }

# Assemble SP-DOS. Output: build\esp\EFI\BOOT\BOOTX64.EFI, the file UEFI
# firmware looks for on a removable or unconfigured disk.
function Invoke-SpBuild {
    $fasm = Get-SpFasm
    $out  = Join-Path $SpEsp 'EFI\BOOT'
    New-Item -ItemType Directory -Force $out | Out-Null

    $src = Join-Path $SpRoot 'src\boot.asm'
    $efi = Join-Path $out 'BOOTX64.EFI'
    & $fasm $src $efi | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "FASM reported errors in $src." }

    # The programs (chapter 17): COMMAND, and every .asm in src\programs,
    # into the boot disk's SPDOS folder. The test programs go into
    # build\testprogs, which tests can attach as a volume.
    $spdos = Join-Path $SpEsp 'SPDOS'
    New-Item -ItemType Directory -Force $spdos | Out-Null
    Invoke-SpProgram (Join-Path $SpRoot 'src\command\main.asm') (Join-Path $spdos 'COMMAND.SPX')
    foreach ($p in Get-ChildItem (Join-Path $SpRoot 'src\programs\*.asm') -ErrorAction SilentlyContinue) {
        Invoke-SpProgram $p.FullName (Join-Path $spdos ($p.BaseName.ToUpper() + '.SPX'))
    }
    Invoke-SpFasmPort (Join-Path $spdos 'FASM.SPX')
    # (FASM's license goes wherever FASM goes.)
    Copy-Item (Join-Path $SpRoot 'fasm\LICENSE.TXT') (Join-Path $spdos 'FASM-LICENSE.TXT')
    # The manuals, which SPWRITE shows. (Their names have up to eight characters.
    # The ones with longer names in docs\spw are for reading outside SP-DOS.)
    $manuals = @(Get-ChildItem (Join-Path $SpRoot 'docs\spw\*.SPW') | Where-Object { $_.BaseName.Length -le 8 })
    $docs = Join-Path $SpEsp 'DOCS'
    New-Item -ItemType Directory -Force $docs | Out-Null
    $manuals | Copy-Item -Destination $docs -Force
    # The example programs: assembled here to check them, and put on the disk
    # as source only, for the reader to assemble.
    $examples = Join-Path $SpEsp 'EXAMPLES'
    New-Item -ItemType Directory -Force $examples | Out-Null
    Copy-Item (Join-Path $SpRoot 'examples\*') $examples -Recurse -Force
    $built = Join-Path $SpBuild 'examples'
    New-Item -ItemType Directory -Force $built | Out-Null
    foreach ($p in Get-ChildItem (Join-Path $SpRoot 'examples\*.ASM')) {
        Invoke-SpProgram $p.FullName (Join-Path $built ($p.BaseName + '.SPX'))
    }
    $tests = Join-Path $SpBuild 'testprogs'
    New-Item -ItemType Directory -Force $tests | Out-Null
    $more = @(Get-ChildItem (Join-Path $SpRoot 'tests\programs\*.asm') -ErrorAction SilentlyContinue) +
            @(Get-ChildItem (Join-Path $SpRoot 'src\programs\template\*.asm') -ErrorAction SilentlyContinue)
    foreach ($p in $more) {
        Invoke-SpProgram $p.FullName (Join-Path $tests ($p.BaseName.ToUpper() + '.SPX'))
    }
    # SP-DOS's own source, laid out to be a disk, so that SP-DOS can build
    # itself (selfbuild\README.md).
    $srcDisk = Join-Path $SpBuild 'srcdisk'
    if (Test-Path $srcDisk) { Remove-Item $srcDisk -Recurse -Force }
    New-Item -ItemType Directory -Force $srcDisk | Out-Null
    foreach ($d in 'src', 'include', 'fasm', 'selfbuild', 'examples') { Copy-Item (Join-Path $SpRoot $d) $srcDisk -Recurse }
    $spw = Join-Path $srcDisk 'docs\spw'
    New-Item -ItemType Directory -Force $spw | Out-Null
    $manuals | Copy-Item -Destination $spw
    return $efi
}

# Assemble one program into an .SPX file, twice: at the usual origin and
# at another one. The two must be byte for byte the same; if not, the
# program holds an address that only works at one place in memory (see
# include\program.inc), and it would crash wherever it was loaded.
function Invoke-SpProgram([string]$Source, [string]$Output) {
    $fasm = Get-SpFasm
    $env:INCLUDE = (@('include', 'src\lib', 'src\programs\lib') | ForEach-Object { Join-Path $SpRoot $_ }) -join ';'
    & $fasm $Source $Output | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "FASM reported errors in $Source." }
    $check = "$Output.check"
    & $fasm -d SPX_ORG=0x20000000000 $Source $check | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "FASM reported errors in $Source (second origin)." }
    $a = [IO.File]::ReadAllBytes($Output)
    $b = [IO.File]::ReadAllBytes($check)
    Remove-Item $check
    $bad = @()
    for ($i = 0; $i -lt $a.Length -and $bad.Count -lt 8; $i++) {
        if ($a[$i] -ne $b[$i]) { $bad += ('0x{0:X}' -f $i) }
    }
    if ($a.Length -ne $b.Length -or $bad.Count) {
        Remove-Item $Output
        throw "$Source holds an address of its own (bytes differ at $($bad -join ', ')). Use LEA, or a distance between two labels."
    }
}

# Build FASM itself as an SP-DOS program (fasm\README.md). FASM's core only
# works at the address it's assembled for, so it's assembled at three, and
# fasm\spdos\relocs.asm compares them to find the addresses inside it.
function Invoke-SpFasmPort([string]$Output) {
    $fasm = Get-SpFasm
    $dir = Join-Path $SpBuild 'fasm'
    New-Item -ItemType Directory -Force $dir | Out-Null
    $src = Join-Path $SpRoot 'fasm\spdos\fasm.asm'
    foreach ($c in @('0x10000000', 'core.bin'), @('0x11000000', 'core2.bin'), @('0x2345E000', 'core3.bin')) {
        & $fasm -d "CORE_ORG=$($c[0])" $src (Join-Path $dir $c[1]) | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "FASM reported errors in $src." }
    }
    & $fasm (Join-Path $SpRoot 'fasm\spdos\relocs.asm') (Join-Path $dir 'core.rel') | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "FASM's core can't be moved." }
    Invoke-SpProgram (Join-Path $SpRoot 'fasm\spdos\program.asm') $Output
}

# Put together QEMU's arguments.
#   -Serial : what to do with the serial port, e.g. 'stdio' or
#             'tcp:127.0.0.1:5555,server=on,wait=on'
#   -Headless : no window at all (used by the tests)
#   -QmpPort  : open QEMU's control port (QMP) on this local TCP port, so a
#               test can press keys on the emulated PC keyboard (chapter 28)
#   -BootImage: start from this disk image, plugged in as a USB stick,
#               instead of from the folder -Boot (chapter 25)
#   -SecureBoot : use the firmware build that offers Secure Boot (chapter
#               25). It starts in setup mode, with no keys, so it still
#               starts SP-DOS.
function Get-SpQemuArgs {
    param([string]$Serial = 'none', [switch]$Headless, [object[]]$Disks = @(), [string]$Boot = $SpEsp, [int]$QmpPort = 0,
          [string]$BootImage = '', [switch]$SecureBoot)

    $qemu  = Get-SpQemu
    $share = Join-Path (Split-Path -Parent $qemu) 'share'
    $code  = Join-Path $share $(if ($SecureBoot) { 'edk2-x86_64-secure-code.fd' } else { 'edk2-x86_64-code.fd' })
    $varsT = Join-Path $share 'edk2-i386-vars.fd'
    foreach ($f in @($code, $varsT)) {
        if (-not (Test-Path $f)) { throw "QEMU's UEFI firmware file is missing: $f" }
    }

    # The firmware keeps its settings in a "variables" file it may write
    # to. Each run gets a fresh copy, so runs never affect each other.
    New-Item -ItemType Directory -Force $SpBuild | Out-Null
    $vars = Join-Path $SpBuild 'vars.fd'
    Copy-Item $varsT $vars -Force

    $a = @(
        '-machine', $(if ($SecureBoot) { 'q35,smm=on' } else { 'q35' }),
        '-m', '256M',
        '-drive', ('if=pflash,format=raw,readonly=on,file=' + (ConvertTo-SpQemuPath $code)),
        '-drive', ('if=pflash,format=raw,file=' + (ConvertTo-SpQemuPath $vars)),
        '-net', 'none',
        '-serial', $Serial
    )
    # The Secure Boot firmware keeps its settings where only its own
    # protected code (SMM) may write them.
    if ($SecureBoot) { $a += @('-global', 'driver=cfi.pflash01,property=secure,value=on') }
    # A USB 3 (xHCI) controller, for a USB stick to boot from or USB disks.
    if ($BootImage -or @($Disks | Where-Object { $_.Usb }).Count) { $a += @('-device', 'qemu-xhci,id=xhci') }
    if ($BootImage) {
        # A USB stick: a USB disk on that controller.
        $a += @('-drive', ('if=none,id=stick,format=raw,file=' + (ConvertTo-SpQemuPath $BootImage)),
                '-device', 'usb-storage,bus=xhci.0,drive=stick,removable=on')
    } else {
        # build\esp served to the PC as a read-only FAT disk named SYSTEM.
        # It's attached as a virtio disk because QEMU's SATA disks can't be
        # read-only.
        $a += @('-drive', ('if=virtio,format=raw,readonly=on,file.driver=vvfat,file.label=SYSTEM,file.dir=' + (ConvertTo-SpQemuPath $Boot)))
    }
    # More disks: a folder served as a FAT volume, @{ Dir = ...; Label =
    # ... (or none) } (QEMU's writable folder disks are unreliable, so these
    # are for reading), or a disk image file, @{ Image = ... }, for writing.
    $u = 0
    foreach ($d in $Disks) {
        if ($d.Image -and $d.Usb) {    # chapter 25: an image as a USB disk that
            $u++                       # says it's fixed, like a USB hard disk
            $a += @('-drive', ("if=none,id=usb$u,format=raw,file=" + (ConvertTo-SpQemuPath $d.Image)),
                    '-device', "usb-storage,bus=xhci.0,drive=usb$u,removable=off")
            continue
        }
        if ($d.Image) {                # a disk image file: always writable
            $a += @('-drive', ('if=virtio,format=raw,file=' + (ConvertTo-SpQemuPath $d.Image)))
            continue
        }
        $spec = 'if=virtio,format=raw,file.driver=vvfat,file.dir=' + (ConvertTo-SpQemuPath $d.Dir)
        if ($d.Label) { $spec += ',file.label=' + $d.Label }
        if ($d.Writable) { $spec += ',file.rw=on' } else { $spec += ',readonly=on' }
        $a += @('-drive', $spec)
    }
    if ($Headless) { $a += @('-display', 'none', '-monitor', 'none') }
    if ($QmpPort) { $a += @('-qmp', "tcp:127.0.0.1:$QmpPort,server=on,wait=off") }
    return ,$a
}

# Turn an argument list into one command-line string for Start-Process,
# quoting anything that contains a space.
function Join-SpArgs([string[]]$List) {
    ($List | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
}

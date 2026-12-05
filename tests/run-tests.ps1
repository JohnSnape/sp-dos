# SP-DOS - run-tests.ps1
# Build SP-DOS, then run every test in tests\cases. Each test boots SP-DOS
# in QEMU with no window, talks to it through the serial port, and checks
# what comes back.
#
#   powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1
#   powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1 ch01*
#
# Test files (tests\cases\*.test) are plain text, one command per line:
#
#   # a comment
#   disk <folder> [label|-] [rw]
#                       attach tests\disks\<folder> as another FAT volume,
#                       with that label (- for QEMU's default, BLANK for
#                       an all-spaces label: no label); rw lets SP-DOS write
#                       to a fresh copy
#                       (a folder not in tests\disks is looked for in
#                       build: "disk testprogs PROGS" attaches the test
#                       programs from tests\programs)
#   bootfiles <folder>  boot from a copy of build\esp with the files of
#                       tests\disks\<folder> added (a STARTUP.BAT, say)
#   image <label> [MB] [mbr|gpt]
#                       attach a fresh, blank, writable FAT16 disk image
#                       (in a partition, with an MBR or GPT, if asked;
#                       FAT12 or FAT32 with fat12 / fat32 at the end;
#                       all zeros, no volume, with blank; attached as a
#                       fixed USB disk instead of an internal one with usb)
#                       (tools\mkfat.ps1) with that volume label
#   usbboot [MB]        boot from a USB stick image made by tools\mkusb.ps1
#                       from build\esp (64 MB unless given), instead of
#                       from the build\esp folder (chapter 25)
#   securefirmware      use the firmware build that offers Secure Boot
#   timeout 30          seconds allowed for each following expect (default 30)
#   expect <regex>      wait until the output matches <regex>
#   reject <regex>      fail if anything seen so far matches <regex>
#   send <text>         type <text>
#   slow <text>         type <text> one character at a time, 40 ms apart
#                       (for full-screen programs that redraw after each key)
#   sendline <text>     type <text> and press Enter
#   key <name>          press a special key: enter, backspace, tab, esc, up,
#                       down, left, right, home, end, insert, delete,
#                       pageup, pagedown
#   wait <ms>           pause for that many milliseconds
#   pckey <k> [<k>...]  press keys on the emulated PC keyboard, not the
#                       serial line (the serial line can't send Alt).
#                       Each <k> is a QEMU key name (e, kp_0, apostrophe,
#                       grave_accent...) or several joined by + to press
#                       together (shift+grave_accent is ~)
#   pcdown <k>          hold a key down on the PC keyboard (pcdown alt)
#   pcup <k>            let it go
#   exited              wait until SP-DOS has switched the emulated PC off
#
# Each expect searches only the output after the previous match, so a test
# reads in order, like a conversation. Transcripts are saved in tests\out.

param([string]$Filter = '*')

. "$PSScriptRoot\..\tools\common.ps1"

$casesDir = Join-Path $PSScriptRoot 'cases'
$outDir   = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $outDir | Out-Null

Invoke-SpBuild | Out-Null
$qemu = Get-SpQemu

# Terminal control codes the firmware sends (cursor moves, colors). They
# are stripped so tests can match plain text.
$escCodes = "\x1b\[[0-9;=?]*[A-Za-z]|\x1b[()][A-Za-z0-9]|\r"

$esc = [char]27
# QEMU's firmware reads its serial port as a "VT100+" terminal. Arrows are
# the usual ESC [ A-D; the other special keys are ESC and one character
# (found by trying them, chapter 4).
$keys = @{
    'enter' = "`r"; 'backspace' = [string][char]8; 'tab' = "`t"; 'esc' = [string]$esc
    'up' = "$esc[A"; 'down' = "$esc[B"; 'right' = "$esc[C"; 'left' = "$esc[D"
    'home' = "${esc}h"; 'end' = "${esc}k"; 'insert' = "$esc+"; 'delete' = "$esc-"
    'pageup' = "${esc}?"; 'pagedown' = "$esc/"
    'f1' = "${esc}1"; 'f2' = "${esc}2"
}

function Get-FreePort {
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $p = $l.LocalEndpoint.Port; $l.Stop(); return $p
}

function Invoke-SpTest([System.IO.FileInfo]$Case) {
    $name = $Case.BaseName
    $port = Get-FreePort
    # "disk <folder> [label] [rw]" lines attach folders from tests\disks as
    # more volumes. A writable one is copied fresh into tests\out first, so
    # a test can never change the original.
    $disks = @()
    $boot = $SpEsp
    $usb = ''
    $secure = $false
    foreach ($dl in Get-Content $Case.FullName) {
        if ($dl -match '^\s*usbboot(?:\s+(\d+))?\s*$') {
            $usb = Join-Path $outDir "$name-usb.img"
            $mb = if ($Matches[1]) { [int]$Matches[1] } else { 64 }
            & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '..\tools\mkusb.ps1') -Image $usb -SizeMB $mb -NoBuild | Out-Null
            continue
        }
        if ($dl -match '^\s*securefirmware\s*$') { $secure = $true; continue }
        if ($dl -match '^\s*bootfiles\s+(\S+)\s*$') {
            $boot = Join-Path $outDir "boot-$name"
            if (Test-Path $boot) { Remove-Item $boot -Recurse -Force }
            Copy-Item $SpEsp $boot -Recurse
            Copy-Item (Join-Path $PSScriptRoot "disks\$($Matches[1])\*") $boot -Recurse -Force
            continue
        }
        if ($dl -match '^\s*disk\s+(\S+)(?:\s+(\S+))?(?:\s+(rw))?\s*$') {
            $src = Join-Path $PSScriptRoot "disks\$($Matches[1])"
            if (-not (Test-Path $src)) {        # e.g. build\testprogs (chapter 17)
                $src = Join-Path $PSScriptRoot "..\build\$($Matches[1])"
            }
            $label = if ($Matches[2] -and $Matches[2] -ne '-') { $Matches[2] } else { $null }
            if ($label -eq 'BLANK') { $label = ' ' * 11 }   # a label of only spaces: "no label"
            $rw = [bool]$Matches[3]
            $dir = $src
            if ($rw) {
                $dir = Join-Path $outDir "disks\$name-$($Matches[1])"
                if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
                New-Item -ItemType Directory -Force $dir | Out-Null
                Copy-Item "$src\*" $dir -Recurse -Force
            }
            $disks += @{ Dir = $dir; Label = $label; Writable = $rw }
        }
        elseif ($dl -match '^\s*image\s+(\S+)(?:\s+(\d+))?(?:\s+(mbr|gpt))?(?:\s+fat(12|16|32))?(?:\s+(blank))?(?:\s+(usb))?\s*$') {
            # "image <label> [MB]": a fresh, blank, writable FAT16 disk image.
            $img = Join-Path $outDir "$name-$($Matches[1]).img"
            $mb = if ($Matches[2]) { [int]$Matches[2] } else { 16 }
            $table = @()
            if ($Matches[3] -eq 'mbr') { $table = @('-Mbr') }
            if ($Matches[3] -eq 'gpt') { $table = @('-Gpt') }
            if ($Matches[4]) { $table += @('-Fat', $Matches[4]) }
            if ($Matches[5]) { $table = @('-Blank') }
            & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot '..\tools\mkfat.ps1') -Path $img -Label $Matches[1] -SizeMB $mb @table | Out-Null
            $disks += @{ Image = $img; Usb = [bool]$Matches[6] }
        }
    }
    $qmpPort = Get-FreePort
    $qemuArgs = Get-SpQemuArgs -Headless -Serial "tcp:127.0.0.1:$port,server=on,wait=on" -Disks $disks -Boot $boot -QmpPort $qmpPort -BootImage $usb -SecureBoot:$secure
    $errLog = Join-Path $outDir "$name.qemu.txt"
    $proc = Start-Process -FilePath $qemu -ArgumentList (Join-SpArgs $qemuArgs) `
        -NoNewWindow -PassThru -RedirectStandardError $errLog

    $client = New-Object System.Net.Sockets.TcpClient
    $deadline = (Get-Date).AddSeconds(15)
    while (-not $client.Connected) {
        try { $client.Connect('127.0.0.1', $port) }
        catch {
            if ((Get-Date) -gt $deadline -or $proc.HasExited) {
                if (-not $proc.HasExited) { $proc.Kill() }
                return @{ Pass = $false; Why = "could not connect to QEMU's serial port (see $errLog)" }
            }
            Start-Sleep -Milliseconds 200
        }
    }
    $stream = $client.GetStream()
    $buf = New-Object byte[] 4096
    $script:raw = ''
    $clean = ''
    $pos = 0              # where the next expect starts searching
    $timeout = 30
    $result = @{ Pass = $true; Why = '' }

    # Read whatever has arrived; return the cleaned transcript.
    function Read-Serial {
        while ($stream.DataAvailable) {
            $n = $stream.Read($buf, 0, $buf.Length)
            $script:raw += [System.Text.Encoding]::ASCII.GetString($buf, 0, $n)
        }
        return ($script:raw -replace $escCodes, '')
    }

    # QEMU's control port, opened the first time a test presses a PC key.
    $script:qmp = $null
    function Send-Qmp([string]$Json) {
        if (-not $script:qmp) {
            $c = New-Object System.Net.Sockets.TcpClient
            $c.Connect('127.0.0.1', $qmpPort)
            $s = $c.GetStream()
            $s.ReadTimeout = 10000
            $script:qmp = @{ Client = $c; Reader = New-Object System.IO.StreamReader($s); Writer = New-Object System.IO.StreamWriter($s) }
            $script:qmp.Writer.AutoFlush = $true
            [void]$script:qmp.Reader.ReadLine()                     # QEMU's greeting
            $script:qmp.Writer.WriteLine('{"execute":"qmp_capabilities"}')
            while ($true) {
                $r = $script:qmp.Reader.ReadLine()
                if ($null -eq $r) { throw 'QMP: QEMU closed its control port' }
                if ($r -match '"return"') { break }
            }
        }
        $script:qmp.Writer.WriteLine($Json)
        while ($true) {                                             # skip events
            $r = $script:qmp.Reader.ReadLine()
            if ($null -eq $r) { throw 'QMP: QEMU closed its control port' }
            if ($r -match '"return"') { return }
            if ($r -match '"error"') { throw "QMP: $r" }
        }
    }
    function Send-PcKeys([string[]]$Names, [bool]$Down) {
        $ev = ($Names | ForEach-Object {
            '{"type":"key","data":{"down":' + $Down.ToString().ToLower() + ',"key":{"type":"qcode","data":"' + $_ + '"}}}'
        }) -join ','
        Send-Qmp ('{"execute":"input-send-event","arguments":{"events":[' + $ev + ']}}')
        Start-Sleep -Milliseconds 60
    }

    $lineNo = 0
    foreach ($line in Get-Content $Case.FullName) {
        $lineNo++
        $t = $line.Trim()
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        $cmd, $arg = $t -split '\s+', 2
        try {
        switch ($cmd) {
            'timeout'  { $timeout = [int]$arg }
            'disk'     { }                       # (handled before QEMU starts)
            'image'    { }
            'bootfiles' { }
            'usbboot'  { }
            'securefirmware' { }
            'expect'   {
                $until = (Get-Date).AddSeconds($timeout)
                $found = $false
                while ((Get-Date) -lt $until) {
                    # Note whether QEMU has stopped BEFORE reading, so the
                    # last output (BYE's "Goodbye!", say) is always read
                    # after QEMU has gone, never lost in between.
                    $exited = $proc.HasExited
                    $clean = Read-Serial
                    $m = [regex]::Match($clean.Substring($pos), $arg)
                    if ($m.Success) { $pos += $m.Index + $m.Length; $found = $true; break }
                    if ($exited) { break }
                    Start-Sleep -Milliseconds 10
                }
                if (-not $found) {
                    $result = @{ Pass = $false; Why = "line ${lineNo}: never saw /$arg/ within $timeout s" }
                }
            }
            'reject'   {
                $clean = Read-Serial
                if ($clean -match $arg) {
                    $result = @{ Pass = $false; Why = "line ${lineNo}: output matched forbidden /$arg/" }
                }
            }
            'send'     { $b = [System.Text.Encoding]::ASCII.GetBytes($arg); $stream.Write($b, 0, $b.Length) }
            'slow'     {
                foreach ($c in [System.Text.Encoding]::ASCII.GetBytes($arg)) {
                    $stream.Write([byte[]]@($c), 0, 1); Start-Sleep -Milliseconds 40
                }
            }
            'sendline' { $b = [System.Text.Encoding]::ASCII.GetBytes($arg + "`r"); $stream.Write($b, 0, $b.Length) }
            'key'      {
                # A special key, sent the way a terminal sends it (VT100
                # escape sequences); the firmware turns these into scan codes.
                $seq = $keys[$arg.Trim().ToLower()]
                if (-not $seq) { $result = @{ Pass = $false; Why = "line ${lineNo}: unknown key '$arg'" } }
                else { $b = [System.Text.Encoding]::ASCII.GetBytes($seq); $stream.Write($b, 0, $b.Length); Start-Sleep -Milliseconds 150 }
            }
            'wait'     { Start-Sleep -Milliseconds ([int]$arg) }
            'exited'   {
                # The emulated PC must switch itself off (QEMU exits).
                if (-not $proc.WaitForExit($timeout * 1000)) {
                    $result = @{ Pass = $false; Why = "line ${lineNo}: QEMU still running after $timeout s" }
                }
            }
            'pckey'    {
                foreach ($combo in ($arg -split '\s+' | Where-Object { $_ })) {
                    $names = $combo -split '\+'
                    Send-PcKeys $names $true
                    [array]::Reverse($names)
                    Send-PcKeys $names $false
                }
            }
            'pcdown'   { Send-PcKeys @($arg.Trim()) $true }
            'pcup'     { Send-PcKeys @($arg.Trim()) $false }
            'sendhex'  {
                # Raw bytes, written in hex: "sendhex 1B 5B 41" sends ESC [ A.
                $b = [byte[]]($arg -split '\s+' | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) })
                $stream.Write($b, 0, $b.Length); Start-Sleep -Milliseconds 150
            }
            default    { $result = @{ Pass = $false; Why = "line ${lineNo}: unknown command '$cmd'" } }
        }
        } catch { $result = @{ Pass = $false; Why = "line ${lineNo}: $_" } }
        if (-not $result.Pass) { break }
    }

    Start-Sleep -Milliseconds 200
    $clean = Read-Serial
    Set-Content -Path (Join-Path $outDir "$name.log") -Value $clean -Encoding ASCII
    $client.Close()
    if ($script:qmp) { $script:qmp.Client.Close() }
    if (-not $proc.HasExited) { $proc.Kill() }
    return $result
}

$cases = Get-ChildItem $casesDir -Filter "$Filter.test" | Sort-Object Name
if (-not $cases) { Write-Host "No tests match '$Filter'."; exit 1 }

$failed = 0
foreach ($c in $cases) {
    $started = Get-Date
    $r = Invoke-SpTest $c
    $secs = [int]((Get-Date) - $started).TotalSeconds
    if ($r.Pass) {
        Write-Host ("PASS  {0}  ({1} s)" -f $c.BaseName, $secs)
    } else {
        $failed++
        Write-Host ("FAIL  {0}  ({1} s): {2}" -f $c.BaseName, $secs, $r.Why)
        Write-Host "      transcript: tests\out\$($c.BaseName).log"
    }
}
Write-Host ("{0} passed, {1} failed" -f ($cases.Count - $failed), $failed)
exit $failed

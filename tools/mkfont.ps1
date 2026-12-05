# SP-DOS - mkfont.ps1
# Make a typeface for SP-DOS from a font that's installed in Windows.
#
#   powershell -ExecutionPolicy Bypass -File tools\mkfont.ps1 -Font Consolas -Out CONSOLAS.PSF
#   powershell -ExecutionPolicy Bypass -File tools\mkfont.ps1 -Font 'Courier New' -Height 24 -Bold -Out COURIER.PSF
#
# Copy the file to SP-DOS's stick, and type MODE -F with its name there.
#
# SP-DOS gives every letter the same width, so choose a font that does too
# (Consolas, Cascadia Mono, Courier New, Lucida Console). Height is in pixels,
# 12 to 64. 16 is small, and 32 suits a screen of 1920 x 1080.
#
# Most fonts belong to someone. Making a file for yourself is one thing, and
# giving it to others another: look at the font's license first.

param(
    [Parameter(Mandatory)] [string]$Font,
    [Parameter(Mandatory)] [string]$Out,
    [ValidateRange(12, 64)] [int]$Height = 32,
    [switch]$Bold
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$style = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
$format = [Drawing.StringFormat]::GenericTypographic.Clone()
$format.FormatFlags = $format.FormatFlags -bor [Drawing.StringFormatFlags]::MeasureTrailingSpaces
$bitmap = New-Object Drawing.Bitmap 128, 128
$g = [Drawing.Graphics]::FromImage($bitmap)
$g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::SingleBitPerPixelGridFit

# The largest size whose lines, with the room above and below the letters,
# aren't higher than that.
$family = New-Object Drawing.FontFamily $Font
if ($family.Name -ne $Font) { throw "Windows has no font called '$Font'." }
$ratio = ($family.GetCellAscent($style) + $family.GetCellDescent($style)) / $family.GetEmHeight($style)
$face = New-Object Drawing.Font $family, ([Math]::Floor($Height / $ratio)), $style, ([Drawing.GraphicsUnit]::Pixel)
$wide = $g.MeasureString(('M' * 10), $face, 1000, $format).Width / 10
$thin = $g.MeasureString(('i' * 10), $face, 1000, $format).Width / 10
if ([Math]::Abs($wide - $thin) -gt 0.5) { Write-Warning "The letters of '$Font' aren't all equally wide. They'll look uneven, or cut off." }
$width = [int][Math]::Round($wide)
if ($width -lt 4 -or $width -gt 32) { throw "The letters would be $width pixels wide. SP-DOS takes 4 to 32." }

# The file: a header, the letters in Windows-1252's order, and a table that
# says in UTF-8 which character each one is.
$perLine = [int][Math]::Floor(($width + 7) / 8)
$file = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $file
foreach ($n in 2253043058, 0, 32, 1, 256, ($Height * $perLine), $Height, $width) { $w.Write([uint32]$n) }
$cp1252 = [Text.Encoding]::GetEncoding(1252)
$text = New-Object 'string[]' 256
foreach ($c in 0..255) {
    $used = $c -ge 32 -and $c -notin 127, 129, 141, 143, 144, 157
    $text[$c] = if ($used) { $cp1252.GetString([byte[]]@($c)) } else { '' }
    $g.Clear([Drawing.Color]::Black)
    if ($used) { $g.DrawString($text[$c], $face, [Drawing.Brushes]::White, 0, 0, $format) }
    foreach ($y in 0..($Height - 1)) {
        foreach ($b in 0..($perLine - 1)) {
            $bits = 0
            foreach ($i in 0..7) {
                $x = $b * 8 + $i
                $bits = $bits * 2
                if ($x -lt $width -and $bitmap.GetPixel($x, $y).R -gt 127) { $bits++ }
            }
            $w.Write([byte]$bits)
        }
    }
}
foreach ($c in 0..255) {
    $w.Write([Text.Encoding]::UTF8.GetBytes($text[$c]))
    $w.Write([byte]255)
}
$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
[IO.File]::WriteAllBytes($path, $file.ToArray())
Write-Host "$path`: $Font, $width x $Height pixels"

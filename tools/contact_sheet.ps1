param(
    [Parameter(Mandatory = $true)][string]$Dir,
    [string]$Pattern = "*.jpg",
    [int]$Cols = 4,
    [int]$Every = 6,
    [int]$Width = 400,
    [string]$Out = ""
)
# Tiles screencast frames from tools/smoke.ps1 (startcast/stopcast) into one image,
# so a few seconds of motion can be reviewed at a glance.
Add-Type -AssemblyName System.Drawing
$files = Get-ChildItem $Dir -Filter $Pattern | Sort-Object Name
$pick = @()
for ($i = 0; $i -lt $files.Count; $i += $Every) { $pick += $files[$i] }
if ($pick.Count -eq 0) { throw "no frames in $Dir matching $Pattern" }
$first = [System.Drawing.Image]::FromFile($pick[0].FullName)
$h = [int]($Width * $first.Height / $first.Width)
$first.Dispose()
$rows = [math]::Ceiling($pick.Count / $Cols)
$sheet = New-Object System.Drawing.Bitmap ($Width * $Cols), ($h * $rows)
$g = [System.Drawing.Graphics]::FromImage($sheet)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
$font = New-Object System.Drawing.Font "Arial", 11
for ($k = 0; $k -lt $pick.Count; $k++) {
    $img = [System.Drawing.Image]::FromFile($pick[$k].FullName)
    $x = ($k % $Cols) * $Width
    $y = [math]::Floor($k / $Cols) * $h
    $g.DrawImage($img, $x, $y, $Width, $h)
    $g.DrawString($pick[$k].BaseName, $font, [System.Drawing.Brushes]::White, $x + 4, $y + 4)
    $img.Dispose()
}
if (-not $Out) { $Out = Join-Path $Dir "sheet.png" }
$sheet.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $sheet.Dispose()
Write-Host "sheet: $Out ($($pick.Count) frames)"

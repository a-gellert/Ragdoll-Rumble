param(
    [string]$Steps = "wait:6;shot:boot",
    [string]$Size = "1600x900",
    [string]$Out = "captures\smoke",
    [string]$Cfg = ""
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$base = Join-Path $root "bundle\web"
$index = Get-ChildItem $base -Recurse -Filter "index.html" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $index) {
    throw "No build found. Run: powershell -File tools/build.ps1"
}

Push-Location $root
try {
    & node (Join-Path $PSScriptRoot "web_smoke.js") $index.DirectoryName (Join-Path $root $Out) "--size=$Size" "--steps=$Steps" "--cfg=$Cfg"
    $code = $LASTEXITCODE
}
finally {
    Pop-Location
}
exit $code

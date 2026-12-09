param(
    [int]$Port = 8080,
    [switch]$NoBrowser
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$base = Join-Path $root "bundle\web"
$index = Get-ChildItem $base -Recurse -Filter "index.html" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $index) {
    Write-Host "No build found. Building..." -ForegroundColor Cyan
    & powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "build.ps1")
    $index = Get-ChildItem $base -Recurse -Filter "index.html" | Select-Object -First 1
}
if (-not $index) {
    throw "Build failed: index.html not found"
}

Write-Host "Serving $($index.DirectoryName)" -ForegroundColor Cyan
Write-Host "Open http://127.0.0.1:$Port/  (Ctrl+C stops the server)" -ForegroundColor Green

if (-not $NoBrowser) {
    Start-Job -ScriptBlock {
        param($url)
        Start-Sleep -Seconds 1
        Start-Process $url
    } -ArgumentList "http://127.0.0.1:$Port/" | Out-Null
}

node (Join-Path $PSScriptRoot "serve.js") $index.DirectoryName $Port

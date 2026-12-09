# Ragdoll Rumble - LuaJIT unit tests for engine-free modules.
# LuaJIT: $env:LUAJIT or ..\_tools\luajit\luajit-64.exe
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$lua = if ($env:LUAJIT) { $env:LUAJIT } else { Join-Path (Split-Path -Parent $root) "_tools\luajit\luajit-64.exe" }
if (-not (Test-Path $lua)) { throw "LuaJIT not found: $lua (set `$env:LUAJIT)" }

Push-Location $root
try {
    & $lua (Join-Path $root "tests\run_tests.lua")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
finally {
    Pop-Location
}
exit 0

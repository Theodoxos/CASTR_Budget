$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Flutter = "flutter"
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    $Flutter = "C:\src\flutter\bin\flutter.bat"
}

Push-Location $Root
try {
    cargo build -p server
    Push-Location (Join-Path $Root "apps\app")
    try {
        & $Flutter run -d windows
    }
    finally {
        Pop-Location
    }
}
finally {
    Pop-Location
}

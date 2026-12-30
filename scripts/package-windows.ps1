$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Flutter = "flutter"
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    $Flutter = "C:\src\flutter\bin\flutter.bat"
}

$Iscc = @(
    "${env:LocalAppData}\Programs\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
    "${env:LocalAppData}\Programs\Inno Setup 7\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 7\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 7\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $Iscc) {
    throw "Inno Setup is not installed. Install it with: winget install JRSoftware.InnoSetup"
}

Push-Location $Root
try {
    cargo build -p server --release
    Push-Location (Join-Path $Root "apps\app")
    try {
        & $Flutter build windows
    }
    finally {
        Pop-Location
    }

    $releaseExe = Join-Path $Root "apps\app\build\windows\x64\runner\Release\CASTR_Budget.exe"
    $serverExe = Join-Path $Root "apps\app\build\windows\x64\runner\Release\server.exe"
    if (-not (Test-Path $releaseExe)) {
        throw "Missing $releaseExe"
    }
    if (-not (Test-Path $serverExe)) {
        throw "Missing $serverExe. Build the release server before packaging."
    }

    $iss = Join-Path $Root "installer\windows\castr_budget.iss"
    & $Iscc $iss
    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup compiler failed."
    }
    Write-Output "Installer: $(Join-Path $Root 'dist\CASTR_Budget_Setup_1.0.0.exe')"
}
finally {
    Pop-Location
}

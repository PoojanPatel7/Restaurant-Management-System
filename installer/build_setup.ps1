$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    # 1. Verify Windows 10/11 SDK headers and libs are installed.
    $winSdkInclude = "C:\Program Files (x86)\Windows Kits\10\Include"
    $winSdkLib = "C:\Program Files (x86)\Windows Kits\10\Lib"
    if (-not (Test-Path $winSdkInclude) -or -not (Test-Path $winSdkLib)) {
        throw "Windows 10/11 SDK is not installed (missing Include/Lib under 'C:\Program Files (x86)\Windows Kits\10'). Install 'Desktop development with C++' with a Windows SDK in Visual Studio Build Tools 2022 first."
    }

    # 2. Build Flutter Windows Release binary.
    Write-Host "==> Building PlateGrid Local (Windows x64 Release)..." -ForegroundColor Cyan
    flutter config --enable-windows-desktop | Out-Null
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --release failed with exit code $LASTEXITCODE"
    }

    $releaseDir = Join-Path $repoRoot "build\windows\x64\runner\Release"
    if (-not (Test-Path (Join-Path $releaseDir "plategrid_local.exe"))) {
        throw "Expected executable not found at $releaseDir\plategrid_local.exe"
    }

    # 3. Bundle MSVC x64 CRT runtime DLLs so target PCs do not need VS Build Tools.
    $crtPattern = "C:\Program Files*\Microsoft Visual Studio\2022\*\VC\Redist\MSVC\*\x64\Microsoft.VC143.CRT"
    $crtDir = Get-ChildItem -Path $crtPattern -Directory -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending |
        Select-Object -First 1
    if ($crtDir) {
        Write-Host "==> Bundling MSVC CRT runtime DLLs from $($crtDir.FullName)..." -ForegroundColor Cyan
        Copy-Item -Path (Join-Path $crtDir.FullName "*.dll") -Destination $releaseDir -Force
    } else {
        Write-Warning "MSVC CRT redistributable folder not found; target PCs may require Microsoft Visual C++ Redistributable (x64)."
    }

    # 4. Locate Inno Setup compiler (ISCC.exe).
    $isccCandidates = @(
        (Get-Command ISCC.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe",
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
    ) | Where-Object { $_ -and (Test-Path $_) }

    $iscc = $isccCandidates | Select-Object -First 1
    if (-not $iscc) {
        throw "Inno Setup 6 (ISCC.exe) not found. Install it with: winget install JRSoftware.InnoSetup --scope user"
    }

    # 5. Compile single shareable installer.
    Write-Host "==> Compiling PlateGridLocal-Setup.exe with $iscc..." -ForegroundColor Cyan
    & $iscc (Join-Path $PSScriptRoot "plategrid_local.iss")
    if ($LASTEXITCODE -ne 0) {
        throw "ISCC failed with exit code $LASTEXITCODE"
    }

    $outputExe = Join-Path $repoRoot "build\installer\PlateGridLocal-Setup.exe"
    if (Test-Path $outputExe) {
        $sizeMb = [Math]::Round((Get-Item $outputExe).Length / 1MB, 2)
        Write-Host "==> DONE: $outputExe ($sizeMb MB)" -ForegroundColor Green
    } else {
        throw "Installer did not appear at $outputExe"
    }
}
finally {
    Pop-Location
}

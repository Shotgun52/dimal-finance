$ErrorActionPreference = 'Stop'
$source = $PSScriptRoot
$stage = Join-Path $env:TEMP ('dimal-build-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $stage | Out-Null
foreach ($item in 'lib','pubspec.yaml','pubspec.lock','.metadata') {
    Copy-Item -LiteralPath (Join-Path $source $item) -Destination $stage -Recurse
}
New-Item -ItemType Directory -Path (Join-Path $stage 'windows/flutter') -Force | Out-Null
foreach ($item in 'windows/CMakeLists.txt','windows/flutter/CMakeLists.txt','windows/runner') {
    Copy-Item -LiteralPath (Join-Path $source $item) -Destination (Join-Path $stage $item) -Recurse
}
$flutter = (Get-Command flutter.bat -ErrorAction SilentlyContinue).Source
if (!$flutter) { $flutter = Join-Path $env:USERPROFILE 'dev/flutter/bin/flutter.bat' }
Push-Location $stage
try {
    & $flutter build windows
    if ($LASTEXITCODE -ne 0) { throw 'Flutter build failed' }
    $output = Join-Path $source 'build/windows/x64/runner/Release'
    New-Item -ItemType Directory -Force -Path $output | Out-Null
    Get-ChildItem -LiteralPath 'build/windows/x64/runner/Release' | Copy-Item -Destination $output -Recurse -Force
    Write-Output (Join-Path $output 'dimal_finance.exe')
} finally { Pop-Location }


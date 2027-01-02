# The checks of this repository, for a working copy and for the CI: the generator, then the C++ it generates.
#
# usage: pwsh ./check.ps1 [dotnet] [cpp]     (default: both)
# Installs nothing. Needs the .NET 10 SDK, and for cpp a C++20 compiler and bash (on Windows, the one of Git).
# The compiler is CXX with CXXFLAGS when set, else the Arm GNU toolchain of ARM_GCC_ROOT, else g++.
# The CMake example and the vendors' SVD files are checked by the CI only.
param([Parameter(ValueFromRemainingArguments)][ValidateSet('dotnet', 'cpp')][string[]]$Part = @('dotnet', 'cpp'))
$ErrorActionPreference = 'Stop'
$env:DOTNET_CLI_UI_LANGUAGE = 'en'
$env:DOTNET_NOLOGO = '1'

function Stop-Check([string]$Message) { Write-Host "FAILED: $Message"; exit 1 }

function Invoke-Step([string]$Name, [scriptblock]$Command) {
    Write-Host "== $Name"
    & $Command
    if ($LASTEXITCODE -ne 0) { Stop-Check $Name }
}

function Find-Bash {
    if (-not $IsWindows) { return 'bash' }
    # Not the bash of the PATH, which is the one of WSL on many machines.
    if (-not (Get-Command git -ErrorAction Ignore)) { Stop-Check 'missing: Git for Windows, for its bash' }
    $bash = Join-Path (git --exec-path) '../../../bin/bash.exe'
    if (-not (Test-Path $bash)) { Stop-Check "missing: the bash of Git for Windows, looked for in $bash" }
    return (Resolve-Path $bash).Path
}

function Set-Compiler {
    if (-not $env:CXX -and $env:ARM_GCC_ROOT) {
        $env:CXX = "$env:ARM_GCC_ROOT/bin/arm-none-eabi-g++".Replace('\', '/')
        if (-not $env:CXXFLAGS) { $env:CXXFLAGS = '-mcpu=cortex-m33 -mthumb' }
    }
    $compiler = if ($env:CXX) { $env:CXX } else { 'g++' }
    if (-not (Get-Command $compiler -ErrorAction Ignore)) {
        Stop-Check "missing: the C++ compiler $compiler (set CXX, or ARM_GCC_ROOT for the Arm GNU toolchain)"
    }
}

Push-Location -LiteralPath $PSScriptRoot
try {
    if (-not (Get-Command dotnet -ErrorAction Ignore)) { Stop-Check 'missing: .NET 10 SDK' }
    dotnet --version *> $null
    if ($LASTEXITCODE -ne 0) { Stop-Check 'missing: .NET 10 SDK, the version global.json asks for' }

    if ('dotnet' -in $Part) {
        Invoke-Step 'restore' { dotnet restore SvdGenerator.sln }
        Invoke-Step 'build' { dotnet build SvdGenerator.sln -c Release --no-restore }
        Invoke-Step 'format' { dotnet format SvdGenerator.sln --verify-no-changes --no-restore }
        Invoke-Step 'unit tests' { dotnet test SvdGenerator.sln -c Release --no-build }
    }
    if ('cpp' -in $Part) {
        $bash = Find-Bash
        Set-Compiler
        Invoke-Step 'C++ tests on the fixture' { & $bash tests/cpp/run.sh }
    }
    Write-Host "PASSED: $($Part -join ', ')"
    exit 0
}
finally {
    Pop-Location
}

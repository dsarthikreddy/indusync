param([switch]$UseBuiltImage)
$ErrorActionPreference = 'Stop'
$image = 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr/compact_full.fs'
Push-Location $PSScriptRoot
try {
    if (!$UseBuiltImage) {
        & "$PSScriptRoot/build-room-cpu.ps1"
        if ($LASTEXITCODE) { throw 'Build failed.' }
    }
    if (!(Test-Path -LiteralPath $image)) { throw 'Build the test image first.' }
    $previous = & python "$PSScriptRoot/check-tricky.py" --detect
    if ($LASTEXITCODE) { throw 'Close the serial viewer using Ctrl+] and try again.' }
    try {
        & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream $image
        & python "$PSScriptRoot/check-tricky.py"
        if ($LASTEXITCODE) { throw 'The board check failed.' }
    } finally {
        if ($previous -eq 'hello') {
            & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream "../tang-nano-9k-hello/$image"
        } else {
            & "$PSScriptRoot/program-cpu.ps1" -Sram
        }
        Write-Output "Restored the $previous demo."
    }
} finally { Pop-Location }

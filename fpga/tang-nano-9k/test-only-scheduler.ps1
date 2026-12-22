param([string]$Port = 'auto')
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'tools/manual_scheduler.py'
& python -u $tool $Port --check-port
if ($LASTEXITCODE) { throw 'Close other serial viewers and check the USB cable.' }

try {
    Write-Output 'Loading the verified scheduler image into SRAM.'
    & "$PSScriptRoot/load-array-release.ps1" -Profile updated-usb
    & python -u $tool $Port
    if ($LASTEXITCODE) { throw 'The scheduler test stopped with an error.' }
} finally {
    Write-Output 'Restoring the normal classroom demo.'
    & "$PSScriptRoot/program-cpu.ps1" -Sram
    & python -u $tool $Port --check-restored
    if ($LASTEXITCODE) { throw 'Could not verify the classroom restore.' }
}

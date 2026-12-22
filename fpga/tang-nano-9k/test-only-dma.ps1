param([string]$Port = 'auto')
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'tools/manual_dma.py'
& python -u $tool $Port --check-port
if ($LASTEXITCODE) { throw 'Close any serial viewer and check the USB connection.' }

try {
    Write-Output 'Loading the existing attendance DMA image into SRAM.'
    & "$PSScriptRoot/load-array-release.ps1" -Profile usb
    & python -u $tool $Port
    if ($LASTEXITCODE) { throw 'The manual DMA test stopped with an error.' }
} finally {
    Write-Output 'Restoring the normal classroom demo.'
    & "$PSScriptRoot/program-cpu.ps1" -Sram
    & python -u $tool $Port --check-restored
    if ($LASTEXITCODE) { throw 'The restored classroom image did not answer on USB.' }
}

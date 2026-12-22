param([string]$Port = 'auto', [switch]$Sweep)
$ErrorActionPreference = 'Stop'
$top = Split-Path $PSScriptRoot -Parent
$tool = Join-Path $PSScriptRoot 'show.py'
$stem = Join-Path $PSScriptRoot 'release/scheduler_lab'
$wanted = (Get-Content -Raw "$stem.sha256").Trim()
if ((Get-FileHash -LiteralPath "$stem.fs").Hash -ne $wanted) {
    throw 'The standalone FPGA image failed its checksum.'
}
& python -u $tool preflight --port $Port
if ($LASTEXITCODE) { throw 'Close any open DMA test or serial monitor before running.' }
try {
    & "$top/program-cpu.ps1" -Sram -Bitstream "$stem.fs"
    $options = if ($Sweep) { @('--sweep') } else { @() }
    & python -u $tool run --port $Port @options
    if ($LASTEXITCODE) { throw 'Standalone scheduler test failed.' }
} finally {
    & "$top/program-cpu.ps1" -Sram
    & python -u $tool restored --port $Port
    if ($LASTEXITCODE) { throw 'Could not verify the classroom restore.' }
}

param([string]$Vivado = 'C:\AMDDesignTools\2026.1\Vivado\bin')
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot 'build/dma-priority-sim'
New-Item -ItemType Directory -Force $out | Out-Null
$rtl = Get-Content "$PSScriptRoot/rtl/files.f" | ForEach-Object { Join-Path $PSScriptRoot $_ }
$extra = @('sha256_core','hmac_sha256') | ForEach-Object { "$PSScriptRoot/rtl/edge/$_.sv" }
Push-Location $out
try {
    & "$Vivado/xvlog.bat" -sv @rtl @extra "$PSScriptRoot/rtl/compact_room.sv" "$PSScriptRoot/sim/tb_dma_priority.sv"
    if ($LASTEXITCODE) { throw 'Compilation failed.' }
    & "$Vivado/xelab.bat" tb_dma_priority -s dma_test --O0 --mt 2
    if ($LASTEXITCODE) { throw 'Elaboration failed.' }
    & "$Vivado/xsim.bat" dma_test -runall -log result.log
    if ($LASTEXITCODE -or !(Select-String result.log -Pattern '^PASS DMA AND PRIORITY SIMULATION' -Quiet)) { throw 'Simulation failed.' }
} finally { Pop-Location }

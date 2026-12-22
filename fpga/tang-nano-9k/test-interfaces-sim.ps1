param([string]$Vivado = 'C:\AMDDesignTools\2026.1\Vivado\bin')
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot 'build/interface-sim'
New-Item -ItemType Directory -Force $out | Out-Null
Push-Location $out
try {
    & "$Vivado/xvlog.bat" -sv "$PSScriptRoot/rtl/uart.v" "$PSScriptRoot/rtl/edge/spi_master.sv" "$PSScriptRoot/rtl/edge/i2c_master.sv" "$PSScriptRoot/sim/tb_interfaces.sv"
    if ($LASTEXITCODE) { throw 'Compilation failed.' }
    & "$Vivado/xelab.bat" tb_interfaces -s io_test --O0 --mt 2
    if ($LASTEXITCODE) { throw 'Elaboration failed.' }
    & "$Vivado/xsim.bat" io_test -runall -log result.log
    if ($LASTEXITCODE -or !(Select-String result.log -Pattern '^PASS interface simulation' -Quiet)) { throw 'Simulation failed.' }
} finally { Pop-Location }

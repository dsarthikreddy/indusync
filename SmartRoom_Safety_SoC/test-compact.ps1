param(
    [string]$Vivado = 'C:\AMDDesignTools\2026.1\Vivado\bin',
    [switch]$GridDsp,
    [string]$GowinModels = 'C:/Gowin/Gowin_V1.9.11.03_Education_x64/IDE/simlib/gw1n/prim_sim.v'
)
$ErrorActionPreference = 'Stop'
$edge = Join-Path (Split-Path $PSScriptRoot) 'CLASSYNC_EdgeSoC/src'
$out = Join-Path $PSScriptRoot 'build/compact-sim'
$extra = @()
if ($GridDsp) {
    $out = Join-Path $PSScriptRoot 'build/compact-sim-dsp'
    $extra = @('-d', 'SMARTROOM_CPU_DSP', $GowinModels)
}
$rtl = Get-Content (Join-Path $PSScriptRoot 'rtl/files.f') | ForEach-Object { Join-Path $PSScriptRoot $_ }
New-Item -ItemType Directory -Force $out | Out-Null
Push-Location $out
try {
    $parts = @('sha256_core','hmac_sha256','spi_master','i2c_master','can_node','eth_mac','hss_link') |
        ForEach-Object { "$edge/$_.sv" }
    & "$Vivado/xvlog.bat" -sv @extra @rtl "$PSScriptRoot/rtl/compact_room.sv" "$PSScriptRoot/rtl/compact_buses.sv" @parts "$PSScriptRoot/sim/tb_compact.sv"
    if ($LASTEXITCODE) { throw 'Compilation failed.' }
    & "$Vivado/xelab.bat" tb_compact -s compact_test --O0 --mt 2
    if ($LASTEXITCODE) { throw 'Elaboration failed.' }
    & "$Vivado/xsim.bat" compact_test -runall -log result.log
    if ($LASTEXITCODE -or !(Select-String result.log -Pattern '^PASS compact' -Quiet)) { throw 'Compact simulation failed.' }
} finally { Pop-Location }

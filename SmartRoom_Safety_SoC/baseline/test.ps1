param([string]$VivadoBin = 'C:\AMDDesignTools\2026.1\Vivado\bin')

$ErrorActionPreference = 'Stop'
$simulation = Join-Path $PSScriptRoot 'build\sim'
New-Item -ItemType Directory -Force $simulation | Out-Null
$previousTemp = $env:TEMP
$previousTmp = $env:TMP
$env:TEMP = $simulation
$env:TMP = $simulation
Push-Location $simulation
try {
    & (Join-Path $VivadoBin 'xvlog.bat') -sv ../../rtl/uart.v ../../rtl/smartroom.v ../../sim/smartroom_tb.sv
    if ($LASTEXITCODE -ne 0) { throw 'xvlog failed' }

    & (Join-Path $VivadoBin 'xelab.bat') smartroom_tb -s smartroom_sim
    if ($LASTEXITCODE -ne 0) { throw 'xelab failed' }

    & (Join-Path $VivadoBin 'xsim.bat') smartroom_sim -runall -log smartroom_sim.log
    if ($LASTEXITCODE -ne 0 -or !(Select-String -Path smartroom_sim.log -Quiet -SimpleMatch 'PASS SmartRoom UART, watchdog, S1 and LEDs')) {
        throw 'SmartRoom simulation failed'
    }
} finally {
    Pop-Location
    $env:TEMP = $previousTemp
    $env:TMP = $previousTmp
}

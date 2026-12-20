param(
    [string]$Gowin = 'C:/Gowin/Gowin_V1.9.11.03_Education_x64/IDE/bin/gw_sh.exe',
    [string]$Compiler,
    [switch]$Board
)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot/build-room-firmware.ps1" -Compiler $Compiler
$env:SMARTROOM_COMPACT_BUSES = '1'
$env:SMARTROOM_PROGRAMMABLE_CPU = '1'
$env:SMARTROOM_CPU_DSP = '1'
& $Gowin "$PSScriptRoot/compact.tcl"
if ($LASTEXITCODE) { throw 'Gowin build failed.' }
$pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
$report = Get-Content -Raw "$pnr/compact_full.rpt.txt"
if ($report -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
    throw 'The CPU image exceeds the strict resource budget.'
}
Write-Output "CPU image routed with $($Matches[1]) logic resources."
if ($Board) {
    & "$PSScriptRoot/show-compact.ps1" -RoomCpu
    if ($LASTEXITCODE) { throw 'Board checks failed.' }
}

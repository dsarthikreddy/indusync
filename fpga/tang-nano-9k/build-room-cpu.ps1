param(
    [string]$Gowin = 'C:/Gowin/Gowin_V1.9.11.03_Education_x64/IDE/bin/gw_sh.exe',
    [string]$Compiler,
    [switch]$Board,
    [switch]$Esp32
)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot/build-room-firmware.ps1" -Compiler $Compiler
$env:SMARTROOM_COMPACT_BUSES = '1'
$env:SMARTROOM_PROGRAMMABLE_CPU = '1'
$env:SMARTROOM_CPU_DSP = '1'
$env:SMARTROOM_ESP32_UART = if ($Esp32) { '1' } else { '0' }
& $Gowin "$PSScriptRoot/compact.tcl"
if ($LASTEXITCODE) { throw 'Gowin build failed.' }
$pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
if ($Esp32) {
    $pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp-esp32/impl/pnr'
}
$report = Get-Content -Raw "$pnr/compact_full.rpt.txt"
if ($report -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
    throw 'The CPU image exceeds the strict resource budget.'
}
Write-Output "CPU image routed with $($Matches[1]) logic resources."
if ($Board) {
    $timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
    if ($timing -notmatch '13\.500\(MHz\)' -or
        $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
        $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
        throw 'The rebuilt CPU image did not pass timing.'
    }
    & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream "$pnr/compact_full.fs"
    if (!$Esp32) { & "$PSScriptRoot/check-cpu.ps1" }
}

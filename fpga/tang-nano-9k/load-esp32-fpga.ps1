param([switch]$LocalBuild)
$ErrorActionPreference = 'Stop'
if (!$LocalBuild) {
    & "$PSScriptRoot/load-array-release.ps1" -Profile esp32
    Write-Output 'Wired FPGA image loaded. Read the output on the ESP32 serial port.'
    return
}
$pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp-esp32/impl/pnr'
if (!(Test-Path -LiteralPath "$pnr/compact_full.fs")) {
    throw 'Run build-room-cpu.ps1 -Esp32 to create the updated wired image first.'
}
$report = Get-Content -Raw "$pnr/compact_full.rpt.txt"
$timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
if ($report -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
    throw 'The wired bitstream does not meet the logic ceiling.'
}
if ($timing -notmatch '13\.500\(MHz\)' -or
    $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
    $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
    throw 'The wired bitstream did not pass timing.'
}
& "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream "$pnr/compact_full.fs"
Write-Output 'Wired FPGA image loaded. Read the output on the ESP32 serial port.'

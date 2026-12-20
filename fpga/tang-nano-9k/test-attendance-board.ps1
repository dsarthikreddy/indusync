param([string]$Port = 'auto', [switch]$LocalBuild)
$ErrorActionPreference = 'Stop'
if ($LocalBuild) {
    $pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
    $resource = Get-Content -Raw "$pnr/compact_full.rpt.txt"
    $timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
    if ($resource -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
        throw 'The routed image does not satisfy the 8,600-logic ceiling.'
    }
    if ($timing -notmatch '13\.500\(MHz\)' -or
        $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
        $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
        throw 'The image did not pass routed timing.'
    }
    & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream "$pnr/compact_full.fs"
} else {
    & "$PSScriptRoot/load-array-release.ps1" -Profile usb
}
& "$PSScriptRoot/check-cpu.ps1" -Port $Port
& python "$PSScriptRoot/tools/attendance_demo.py" $Port --output "$PSScriptRoot/build/attendance-records.json"
if ($LASTEXITCODE) { throw 'Attendance board checks failed.' }
Write-Output 'ATTENDANCE AND CLASSROOM DEMO PASSED'

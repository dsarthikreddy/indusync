param([string]$Port = 'auto', [switch]$LocalBuild)
$ErrorActionPreference = 'Stop'
if ($LocalBuild) {
    $pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
    $resource = Get-Content -Raw "$pnr/compact_full.rpt.txt"
    $timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
    if ($resource -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
        throw 'The routed image exceeds the strict logic limit.'
    }
    if ($timing -notmatch '13\.500\(MHz\)' -or
        $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
        $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
        throw 'The array build did not pass timing.'
    }
    & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream "$pnr/compact_full.fs"
} else {
    & "$PSScriptRoot/load-array-release.ps1" -Profile usb
}
New-Item -ItemType Directory -Force "$PSScriptRoot/build" | Out-Null
Push-Location "$PSScriptRoot/build"
try {
    python -u "$PSScriptRoot/tools/array_lab.py" $Port all
    if ($LASTEXITCODE) { throw 'An array experiment failed.' }
} finally {
    Pop-Location
}

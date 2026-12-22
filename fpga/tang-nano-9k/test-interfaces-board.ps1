param([string]$Port = 'auto', [switch]$LocalBuild)
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'tools/interface_demo.py'
$out = Join-Path $PSScriptRoot 'build/interfaces'
$pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
New-Item -ItemType Directory -Force $out | Out-Null
$log = Join-Path $out 'board.txt'
$image = Join-Path $PSScriptRoot 'release/cpu-array-updated-usb.fs'
$logic = 7591
if ($LocalBuild) {
    $image = Join-Path $pnr 'compact_full.fs'
    $timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
    $report = Get-Content -Raw "$pnr/compact_full.rpt.txt"
    if ($report -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
        throw 'The local build has not passed the logic limit.'
    }
    $logic = $Matches[1]
    if ($timing -notmatch '13\.500\(MHz\)' -or
        $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
        $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
        throw 'The local build has not passed timing.'
    }
}
"Tang Nano 9K | $logic logic resources | $((Get-FileHash $image).Hash)" | Set-Content -Encoding Unicode $log
function Write-InterfaceLog {
    process {
        Add-Content -Encoding Unicode -Path $log -Value $_
        Write-Output $_
    }
}
function Test-USBInterface([string]$Action) {
    & python -u $tool $Port $Action "$out/bytes.csv" | Write-InterfaceLog
    if ($LASTEXITCODE) { throw "Interface test failed at $Action." }
}
Test-USBInterface 'preflight'
try {
    if ($LocalBuild) {
        & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream $image | Out-File "$out/load.txt"
    } else {
        & "$PSScriptRoot/load-array-release.ps1" -Profile updated-usb | Out-File "$out/load.txt"
    }
    & "$PSScriptRoot/check-cpu.ps1" -Port $Port | Write-InterfaceLog
    Test-USBInterface 'run'
} finally {
    & "$PSScriptRoot/program-cpu.ps1" -Sram | Out-File "$out/restore.txt"
    Test-USBInterface 'restored'
}
Write-Output "Results saved in $out"

param([string]$Port = 'auto')
$ErrorActionPreference = 'Stop'
$pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
$report = Get-Content -Raw "$pnr/compact_full.rpt.txt"
$timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
if ($report -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
    throw 'The integrated image exceeds the strict logic limit.'
}
$logic = [int]$Matches[1]
if ($timing -notmatch '13\.500\(MHz\)' -or
    $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
    $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
    throw 'The integrated image did not pass routed timing.'
}
$out = Join-Path $PSScriptRoot 'build/cpu-integration'
New-Item -ItemType Directory -Force $out | Out-Null
$logs = Join-Path $out 'board.txt'
$evidence = "$PSScriptRoot/tools/dma_priority.py"
"Integrated image | $logic logic | SHA256 $((Get-FileHash "$pnr/compact_full.fs").Hash)" |
    Set-Content -Encoding Unicode $logs
function Write-IntegrationLog {
    process {
        Add-Content -Encoding Unicode -Path $logs -Value $_
        Write-Output $_
    }
}
& python -u $evidence $Port preflight $out
if ($LASTEXITCODE) { throw 'USB preflight failed.' }
try {
    & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream "$pnr/compact_full.fs" | Write-IntegrationLog
    # The integration stimulus includes denied-entry samples. Run the
    # normal room sequence before those can start the bench lockout.
    & "$PSScriptRoot/check-cpu.ps1" -Port $Port | Write-IntegrationLog
    & python -u "$PSScriptRoot/tools/cpu_integration.py" $Port | Write-IntegrationLog
    if ($LASTEXITCODE) { throw 'Integration check failed.' }
} finally {
    & "$PSScriptRoot/program-cpu.ps1" -Sram | Write-IntegrationLog
    & python -u $evidence $Port restored $out | Write-IntegrationLog
    if ($LASTEXITCODE) { throw 'Could not verify the original image after restore.' }
}

param(
    [string]$Programmer = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\programmer_cli.exe',
    [switch]$ClassScores,
    [switch]$RoomCpu
)

$ErrorActionPreference = 'Stop'
$pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5/impl/pnr'
if ($RoomCpu) {
    $pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr'
} elseif ($ClassScores) {
    $pnr = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes/impl/pnr'
}
$timing = Get-Content -Raw -LiteralPath (Join-Path $pnr 'compact_full_tr_content.html')
if ($timing -notmatch '13\.500\(MHz\)' -or
    $timing -notmatch '<td>Setup</td>\s*<td>0\.000</td>\s*<td>0</td>' -or
    $timing -notmatch '<td>Hold</td>\s*<td>0\.000</td>\s*<td>0</td>') {
    throw 'The compact design needs a routed 13.5 MHz timing report with zero setup and hold violations.'
}
$report = Get-Content -Raw -LiteralPath (Join-Path $pnr 'compact_full.rpt.txt')
if ($report -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
    throw 'The routed design does not meet the requested strict 8,600-logic limit.'
}
$limit = [int]$Matches[1]
$bitstream = (Resolve-Path -LiteralPath (Join-Path $pnr 'compact_full.fs')).Path
$netlist = Get-Item -LiteralPath (Join-Path (Split-Path $pnr) 'gwsynthesis/compact_full.vg')
if ((Get-Item -LiteralPath $bitstream).LastWriteTimeUtc -lt $netlist.LastWriteTimeUtc) {
    throw 'The compact bitstream is stale. Rebuild before programming.'
}
$scan = & $Programmer --scan --cable-index 4 --channel 0
if ($LASTEXITCODE -or ($scan -join "`n") -notmatch '0x1100481B' -or
    ($scan -join "`n") -notmatch '1 device\(s\) found') {
    throw "Expected one GW1NR-9C on the USB debugger. $scan"
}
Write-Output "Loading compact demo into temporary SRAM ($limit logic resources)."
$result = & $Programmer --device GW1NR-9C --operation_index 2 --fsFile $bitstream --cable-index 4 --channel 0
$code = $LASTEXITCODE
$result | Set-Content (Join-Path $PSScriptRoot 'build/compact-board-program.log')
if ($code -or ($result -join "`n") -notmatch 'Finished\.' -or ($result -join "`n") -match '(?im)^\s*Error:') {
    throw 'SRAM load did not complete. See build/compact-board-program.log.'
}
$terminal = Join-Path $PSScriptRoot 'tools/terminal.py'
& python $terminal auto id
if ($LASTEXITCODE) { exit $LASTEXITCODE }
if ($RoomCpu) {
    & python $terminal auto cpu-demo
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
if ($ClassScores -or $RoomCpu) {
    & python $terminal auto class-demo
} else {
    & python $terminal auto compact-demo
}
if ($LASTEXITCODE) { exit $LASTEXITCODE }
if ($ClassScores -or $RoomCpu) {
    & python $terminal auto demo --check
} else {
    & python $terminal auto demo
}
exit $LASTEXITCODE

param([string]$Port = 'auto', [switch]$Dashboard, [switch]$UsbDashboard, [string]$RoutedDirectory, [switch]$Packaged)
$ErrorActionPreference = 'Stop'
if ($Dashboard -and $UsbDashboard) { throw 'Choose only one display profile.' }
$profile = 'build/compact_full-13m5-classes-cpu-dsp'
if ($Dashboard) { $profile += '-hdmi' }
$pnr = if ($RoutedDirectory) {
    (Resolve-Path -LiteralPath $RoutedDirectory).Path
} else {
    Join-Path $PSScriptRoot "$profile/impl/pnr"
}
$image = Join-Path $pnr 'compact_full.fs'
if ($Packaged) {
    if ($Dashboard -or $RoutedDirectory) { throw 'The packaged image uses USB.' }
    $image = Join-Path $PSScriptRoot 'release/indusync-dashboard-usb.fs'
    $expected = (Get-Content -Raw ([IO.Path]::ChangeExtension($image, 'sha256'))).Trim()
    if ((Get-FileHash -LiteralPath $image).Hash -ne $expected) { throw 'The packaged dashboard image checksum did not match.' }
    $logic = 8352
} else {
    $resource = Get-Content -Raw "$pnr/compact_full.rpt.txt"
    $timing = Get-Content -Raw "$pnr/compact_full_tr_content.html"
    if ($resource -notmatch '(?m)^\s*Logic\s+\|\s*(\d+)/8640' -or [int]$Matches[1] -ge 8600) {
        throw 'The hardware exceeds the logic budget.'
    }
    $logic = [int]$Matches[1]
    if ($timing -notmatch '<td>compact_clk</td>\s*<td>13\.500\(MHz\)</td>') {
        throw 'The routed timing report has no 13.5 MHz CPU clock.'
    }
    $clocks = @('clk', 'compact_clk')
    if ($Dashboard) { $clocks += @('video_pixel', 'video_serial') }
    foreach ($clock in $clocks) {
        foreach ($analysis in @('Setup', 'Hold')) {
            if ($timing -notmatch "<td>$clock</td>\s*<td>$analysis</td>\s*<td>0\.000</td>\s*<td>0</td>") {
                throw "The upgrade image did not pass routed $analysis timing for $clock."
            }
        }
    }
}
$result = Join-Path $PSScriptRoot $(if ($Dashboard) { 'build/dashboard' } elseif ($UsbDashboard) { 'build/dashboard-usb' } else { 'build/upgrade' })
New-Item -ItemType Directory -Force $result | Out-Null
$log = Join-Path $result board.txt
$reportLines = [System.Collections.Generic.List[string]]::new()
$reportLines.Add("Tang Nano 9K | $logic logic | $((Get-FileHash -LiteralPath $image).Hash)")
function Write-UpgradeLog {
    process {
        $reportLines.Add([string]$_)
        Write-Output $_
    }
}
& python -u "$PSScriptRoot/tools/manual_dma.py" $Port --check-port
if ($LASTEXITCODE) { throw 'USB preflight failed.' }
try {
    & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream $image | Write-UpgradeLog
    & "$PSScriptRoot/check-cpu.ps1" -Port $Port | Write-UpgradeLog
    & python -u "$PSScriptRoot/tools/upgrade_board.py" $Port --output $result | Write-UpgradeLog
    if ($LASTEXITCODE) { throw 'Upgrade board checks failed.' }
    if ($Dashboard -or $UsbDashboard) {
        $videoCheck = if ($Dashboard) { @('--expect-hdmi') } else { @() }
        & python -u "$PSScriptRoot/tools/dashboard_board.py" $Port --output $result @videoCheck | Write-UpgradeLog
        if ($LASTEXITCODE) { throw 'Dashboard board checks failed.' }
    }
} finally {
    try {
        & "$PSScriptRoot/program-cpu.ps1" -Sram -Integrated | Write-UpgradeLog
        & "$PSScriptRoot/check-integrated-startup.ps1" -Port $Port | Write-UpgradeLog
    } finally {
        $reportLines | Set-Content -LiteralPath $log -Encoding Unicode
    }
}

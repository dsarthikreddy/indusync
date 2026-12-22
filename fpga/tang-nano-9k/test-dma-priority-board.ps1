param([string]$Port = 'auto', [switch]$LocalBuild)
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'tools/dma_priority.py'
$out = Join-Path $PSScriptRoot 'build/dma-scheduler'
New-Item -ItemType Directory -Force $out | Out-Null
$log = Join-Path $out 'result.txt'
function Invoke-BoardCheck([string]$Action) {
    & python -u $tool $Port $Action $out | ForEach-Object {
        Add-Content -Encoding Unicode -Path $log -Value $_
        Write-Output $_
    }
    if ($LASTEXITCODE) { throw "Board check failed during $Action." }
}
foreach ($name in @('room_cpu','cpu-array-usb')) {
    $stem = Join-Path $PSScriptRoot "release/$name"
    $hash = (Get-FileHash -LiteralPath "$stem.fs" -Algorithm SHA256).Hash
    if ($hash -ne (Get-Content -Raw "$stem.sha256").Trim()) { throw "Bad checksum for $name" }
}
'InduSync | Tang Nano 9K | USB bench only | Synthetic events' | Set-Content -Encoding Unicode $log
Invoke-BoardCheck 'preflight'
try {
    Write-Output 'Loading the temporary CPU-array image. Please leave USB connected.'
    if ($LocalBuild) {
        $local = Join-Path $PSScriptRoot 'build/compact_full-13m5-classes-cpu-dsp/impl/pnr/compact_full.fs'
        & "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream $local | Out-File "$out/load.txt"
    } else {
        & "$PSScriptRoot/load-array-release.ps1" -Profile usb | Out-File "$out/load.txt"
    }
    Invoke-BoardCheck 'run'
} finally {
    Write-Output 'Restoring original classroom demo in SRAM. Flash is unchanged.'
    & "$PSScriptRoot/program-cpu.ps1" -Sram | Out-File "$out/restore.txt"
    Start-Sleep -Milliseconds 400
    Invoke-BoardCheck 'restored'
}
Write-Output 'ALL PASSED - CLASSROOM DEMO RESTORED'
& python "$PSScriptRoot/tools/dma_report.py"
if ($LASTEXITCODE) { throw 'Board passed but report generation failed.' }
Write-Output "Open $out for result.txt, dma.csv and events.csv."

param(
    [switch]$Sram,
    [string]$Bitstream,
    [string]$Programmer = 'C:/Gowin/Gowin_V1.9.11.03_Education_x64/Programmer/bin/programmer_cli.exe'
)
$ErrorActionPreference = 'Stop'
if (!$Bitstream) {
    $Bitstream = Join-Path $PSScriptRoot 'release/room_cpu.fs'
    $expected = (Get-Content (Join-Path $PSScriptRoot 'release/room_cpu.sha256') -Raw).Trim()
    if ((Get-FileHash -LiteralPath $Bitstream -Algorithm SHA256).Hash -ne $expected) {
        throw 'The downloaded FPGA file failed its integrity check.'
    }
} elseif (!$Sram) {
    throw 'A custom bitstream can only be loaded temporarily with -Sram.'
}
$Bitstream = (Resolve-Path -LiteralPath $Bitstream).Path
$scan = & $Programmer --scan --cable-index 4 --channel 0
$scanText = $scan -join "`n"
if ($LASTEXITCODE -or $scanText -notmatch '0x1100481B' -or $scanText -notmatch '1 device\(s\) found') {
    throw "Expected one Tang Nano 9K on the Gowin USB debugger. $scan"
}
$operation = if ($Sram) { 2 } else { 5 }
$result = & $Programmer --device GW1NR-9C --operation_index $operation --fsFile $Bitstream --cable-index 4 --channel 0
$code = $LASTEXITCODE
$out = Join-Path $PSScriptRoot 'build'
New-Item -ItemType Directory -Force $out | Out-Null
$result | Set-Content (Join-Path $out 'program.log')
$result | Select-Object -Last 8
$resultText = $result -join "`n"
if ($code -or $resultText -notmatch 'Finished\.' -or $resultText -match '(?im)^\s*Error:') {
    throw 'Programming failed. See build/program.log.'
}
if (!$Sram) {
    if ($resultText -notmatch 'Program Finished!') { throw 'The flash write did not report completion.' }
    Write-Output 'Unplug USB now, wait five seconds, reconnect, then open Check CPU Demo.cmd.'
}

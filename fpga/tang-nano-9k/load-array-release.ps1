param([ValidateSet('usb','esp32','updated-usb','updated-esp32')][string]$Profile = 'usb')
$ErrorActionPreference = 'Stop'
$stem = Join-Path $PSScriptRoot "release/cpu-array-$Profile"
$image = "$stem.fs"
$expected = (Get-Content "$stem.sha256" -Raw).Trim()
if ((Get-FileHash -LiteralPath $image -Algorithm SHA256).Hash -ne $expected) {
    throw 'The published bitstream failed its integrity check.'
}
& "$PSScriptRoot/program-cpu.ps1" -Sram -Bitstream $image

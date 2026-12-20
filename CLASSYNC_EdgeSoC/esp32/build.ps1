param(
    [ValidateRange(0,48)][int]$RxPin,
    [ValidateRange(0,48)][int]$TxPin
)
$ErrorActionPreference = 'Stop'
if (!$PSBoundParameters.ContainsKey('RxPin') -or !$PSBoundParameters.ContainsKey('TxPin') -or $RxPin -eq $TxPin) {
    throw 'Provide distinct ESP32 bench UART pins with -RxPin and -TxPin.'
}
$arduino = Join-Path $env:USERPROFILE 'AppData\Local\Programs\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe'
$env:ARDUINO_DIRECTORIES_DATA = Join-Path $env:USERPROFILE 'AppData\Local\Arduino15'
$out = Join-Path (Split-Path $PSScriptRoot) 'build\esp32'
$flags = "compiler.cpp.extra_flags=-DEDGESOC_RX_PIN=$RxPin -DEDGESOC_TX_PIN=$TxPin"
& $arduino compile --fqbn esp32:esp32:esp32s3 --build-path $out --build-property $flags (Join-Path $PSScriptRoot 'EdgeSoCBench')
exit $LASTEXITCODE

param([string]$Port = 'auto')
$ErrorActionPreference = 'Stop'
& python -u "$PSScriptRoot/tools/cpu_integration.py" $Port --startup
if ($LASTEXITCODE) { throw 'The integrated image did not pass the USB startup check.' }

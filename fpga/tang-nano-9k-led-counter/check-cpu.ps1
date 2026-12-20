param([string]$Port = 'auto')
$ErrorActionPreference = 'Stop'
$terminal = Join-Path $PSScriptRoot 'tools/terminal.py'
foreach ($action in @('id', 'cpu-demo', 'class-demo', 'demo')) {
    $arguments = @($terminal, $Port, $action)
    if ($action -eq 'demo') { $arguments += '--check' }
    & python @arguments
    if ($LASTEXITCODE) { throw "The $action test failed." }
}
Write-Output 'CPU DEMO PASSED'

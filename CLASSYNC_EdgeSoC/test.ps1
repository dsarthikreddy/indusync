param([string]$VivadoBin = 'C:\AMDDesignTools\2026.1\Vivado\bin', [string[]]$Suite)

$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'src'
$sim = Join-Path $PSScriptRoot 'sim'
$logs = Join-Path $PSScriptRoot 'build\xsim'
$package = Join-Path $source 'edgesoc_pkg.sv'
$rtl = @(Get-ChildItem -LiteralPath $source -Filter '*.sv' | Where-Object Name -ne 'edgesoc_pkg.sv' | ForEach-Object FullName)
$benches = @(Get-ChildItem -LiteralPath $sim -Filter '*.sv' | ForEach-Object FullName)
$suites = [ordered]@{
    tb_iot_ai_edgesoc = 45
    tb_smart_room_controller = 37
    tb_esp32_takeover = 34
    tb_security = 31
    tb_cpu_cluster = 11
    tb_can = 7
    tb_links = 7
    tb_platform = 15
}
if ($Suite) {
    $selected = [ordered]@{}
    foreach ($name in $Suite) {
        if (!$suites.Contains($name)) { throw "Unknown suite $name" }
        $selected[$name] = $suites[$name]
    }
    $suites = $selected
    $logs = Join-Path $logs ($Suite -join '-')
}

New-Item -ItemType Directory -Force $logs | Out-Null
Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'sw') -File -Filter '*.mem' | Copy-Item -Destination $logs
Push-Location $logs
try {
    & (Join-Path $VivadoBin 'xvlog.bat') -sv -i $source -i $sim $package @rtl @benches | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "XSim compilation failed. See $logs\xvlog.log." }

    $failed = @()
    $checks = 0
    foreach ($bench in $suites.Keys) {
        & (Join-Path $VivadoBin 'xelab.bat') $bench -s $bench --O0 --mt 2 -log "$bench-elab.log" | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $failed += $bench
            Write-Output "$bench failed to elaborate. See $bench-elab.log."
            continue
        }

        & (Join-Path $VivadoBin 'xsim.bat') $bench -runall -log "$bench.log" | Out-Null
        $status = $LASTEXITCODE
        $expected = $suites[$bench]
        if ($status -eq 0 -and (Select-String -Path "$bench.log" -Pattern "^ALL $expected TESTS PASSED\s*$" -Quiet)) {
            $checks += $expected
            Write-Output "$bench passed $expected/$expected checks."
        } else {
            $failed += $bench
            Write-Output "$bench did not report all $expected checks passed. See $bench.log."
        }
    }
    $passed = $suites.Count - $failed.Count
    $expectedChecks = ($suites.Values | Measure-Object -Sum).Sum
    Write-Output "$passed/$($suites.Count) suites passed, covering $checks/$expectedChecks checks in passing suites. Logs are in $logs."
    if ($failed.Count) { throw "XSim suite failure: $($failed -join ', ')." }
} finally {
    Pop-Location
}

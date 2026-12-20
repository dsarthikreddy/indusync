param(
    [ValidateSet('tb_fifo','tb_build_a','tb_build_b','tb_uart')]
    [string[]]$Suite = @('tb_fifo','tb_build_a','tb_build_b','tb_uart'),
    [string]$VivadoBin = 'C:\AMDDesignTools\2026.1\Vivado\bin'
)
$ErrorActionPreference = 'Stop'
$rtl = Get-Content (Join-Path $PSScriptRoot 'rtl/files.f') | ForEach-Object { Join-Path $PSScriptRoot $_ }
foreach ($bench in $Suite) {
    $out = Join-Path $PSScriptRoot "build/sim/$bench"
    New-Item -ItemType Directory -Force $out | Out-Null
    Push-Location $out
    try {
        $source = if ($bench -eq 'tb_fifo') { 'sim/tb_fifo.sv' } else { 'sim/tb_uart.sv' }
        & (Join-Path $VivadoBin 'xvlog.bat') -sv @rtl (Join-Path $PSScriptRoot $source) | Out-Null
        if ($LASTEXITCODE) { throw "$bench compilation failed. See $out/xvlog.log." }
        $debugArgs = @(if ($bench -eq 'tb_uart') { '-debug'; 'typical' })
        & (Join-Path $VivadoBin 'xelab.bat') $bench -s $bench @debugArgs | Out-Null
        if ($LASTEXITCODE) { throw "$bench elaboration failed. See $out/xelab.log." }
        $xsim = Join-Path $VivadoBin 'xsim.bat'
        if ($bench -eq 'tb_uart') {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'sim/uart_waveform.tcl') -Destination 'waveform.tcl'
            & $xsim $bench -tclbatch waveform.tcl -log result.log | Out-Null
        } else {
            & $xsim $bench -runall -log result.log | Out-Null
        }
        $result = Select-String -Path result.log -Pattern '^PASS [0-9]+ checks'
        if ($LASTEXITCODE -or !$result) { throw "$bench failed. See $out/result.log." }
        Write-Output "$bench $($result.Line)"
    } finally { Pop-Location }
}

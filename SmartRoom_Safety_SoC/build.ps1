param(
    [ValidateSet('a','b','c')][string[]]$Build = @('a','b','c'),
    [string]$Gowin = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\IDE\bin\gw_sh.exe'
)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    python tools/make_projects.py
    if ($LASTEXITCODE -ne 0) { throw 'Could not generate Gowin project files.' }
    foreach ($variant in $Build) {
        $start = [DateTime]::UtcNow
        $output = & $Gowin "build_$variant.tcl"
        $code = $LASTEXITCODE
        $output | Set-Content "build/gowin-$variant.log"
        $fs = Get-Item "impl/pnr/build_$variant.fs" -ErrorAction SilentlyContinue
        if ($code -ne 0 -or !($output -match 'Bitstream generation completed') -or
            !$fs -or $fs.LastWriteTimeUtc -lt $start.AddSeconds(-1)) {
            $output | Select-Object -Last 25 | Write-Output
            throw "Build $variant failed."
        }
        Write-Output "Built $($fs.FullName)"
    }
} finally { Pop-Location }

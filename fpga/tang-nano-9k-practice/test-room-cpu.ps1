param(
    [string]$Vivado = 'C:/AMDDesignTools/2026.1/Vivado/bin',
    [string]$Compiler
)
$ErrorActionPreference = 'Stop'
if (!$Compiler) {
    $Compiler = (Get-ChildItem "$env:LOCALAPPDATA/Arduino15/packages/esp32/tools" -Recurse -Filter riscv32-esp-elf-gcc.exe |
        Select-Object -First 1).FullName
}
if (!$Compiler) { throw 'Set -Compiler to your RV32 GCC executable.' }
$objcopy = $Compiler -replace 'gcc(\.exe)?$', 'objcopy$1'
$out = Join-Path $PSScriptRoot 'build/room-cpu-sim'
New-Item -ItemType Directory -Force $out | Out-Null
Push-Location $out
try {
    & $Compiler -march=rv32i -mabi=ilp32 -nostdlib '-Wl,-Ttext=0' -o room_cpu_isa.elf "$PSScriptRoot/sim/room_cpu_isa.S"
    if ($LASTEXITCODE) { throw 'ISA test assembly failed.' }
    & $objcopy -O binary -j .text room_cpu_isa.elf room_cpu_isa.bin
    if ($LASTEXITCODE) { throw 'ISA test conversion failed.' }
    $bytes = [IO.File]::ReadAllBytes("$out/room_cpu_isa.bin")
    if ($bytes.Length % 4 -or $bytes.Length -gt 1024) { throw 'ISA test ROM overflow.' }
    $words = for ($i = 0; $i -lt 1024; $i += 4) {
        if ($i -lt $bytes.Length) { '{0:x8}' -f [BitConverter]::ToUInt32($bytes, $i) }
        else { '00100073' }
    }
    $words | Set-Content -Encoding Ascii room_cpu_isa.mem
    & "$Vivado/xvlog.bat" -sv "$PSScriptRoot/rtl/room_rv32i.v" "$PSScriptRoot/sim/tb_room_cpu.sv"
    if ($LASTEXITCODE) { throw 'CPU test compilation failed.' }
    foreach ($pipeline in 0, 1) {
        $top = @('tb_cpu_single', 'tb_cpu_pipeline')[$pipeline]
        & "$Vivado/xelab.bat" $top -s "cpu_$pipeline" --O0 --mt 2
        if ($LASTEXITCODE) { throw 'CPU test elaboration failed.' }
        & "$Vivado/xsim.bat" "cpu_$pipeline" -runall -log "cpu_$pipeline.log"
        if ($LASTEXITCODE -or !(Select-String "cpu_$pipeline.log" -Pattern "^PASS RV32I pipeline=$pipeline " -Quiet)) {
            throw "ISA test failed for PIPELINED=$pipeline."
        }
    }
} finally { Pop-Location }

param([string]$Compiler)
$ErrorActionPreference = 'Stop'
if (!$Compiler) {
    $Compiler = (Get-ChildItem "$env:LOCALAPPDATA/Arduino15/packages/esp32/tools" -Recurse -Filter riscv32-esp-elf-gcc.exe |
        Select-Object -First 1).FullName
}
if (!$Compiler) { throw 'Set -Compiler to your RV32 GCC executable.' }
$objcopy = $Compiler -replace 'gcc(\.exe)?$', 'objcopy$1'
$out = Join-Path $PSScriptRoot 'build/room-cpu-firmware'
New-Item -ItemType Directory -Force $out | Out-Null
& $Compiler -march=rv32i -mabi=ilp32 -Os -ffreestanding -fno-builtin -nostdlib -fno-pic -msmall-data-limit=0 '-Wl,-Ttext=0' '-Wl,-e,room_start' -o "$out/room_cpu.elf" "$PSScriptRoot/firmware/room_cpu.c"
if ($LASTEXITCODE) { throw 'RV32I firmware compilation failed.' }
& $objcopy -O binary -j .text "$out/room_cpu.elf" "$out/room_cpu.bin"
if ($LASTEXITCODE) { throw 'Firmware binary extraction failed.' }
$bytes = [IO.File]::ReadAllBytes("$out/room_cpu.bin")
if ($bytes.Length -eq 0 -or $bytes.Length % 4 -or $bytes.Length -gt 256) {
    throw "Firmware must fit the 64-word ROM. Got $($bytes.Length) bytes."
}
$words = for ($i = 0; $i -lt 256; $i += 4) {
    if ($i -lt $bytes.Length) { '{0:x8}' -f [BitConverter]::ToUInt32($bytes, $i) }
    else { '00100073' }
}
$words | Set-Content -Encoding Ascii "$out/room_cpu.mem"
Write-Output "Built $($bytes.Length)-byte RV32I firmware into room_cpu.mem."

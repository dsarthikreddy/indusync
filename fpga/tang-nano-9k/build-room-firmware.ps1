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
& $Compiler -march=rv32i -mabi=ilp32 -Os -ffreestanding -fno-builtin -nostdlib -fno-pic -msmall-data-limit=0 '-Wl,-Ttext=0x10' '-Wl,-e,room_boot' '-Wl,--section-start=.room_boot=0' '-Wl,--section-start=.room_probe=0x200' -o "$out/room_cpu.elf" "$PSScriptRoot/firmware/room_cpu.c"
if ($LASTEXITCODE) { throw 'RV32I firmware compilation failed.' }
& $objcopy -O binary -j .room_boot -j .text -j .room_probe "$out/room_cpu.elf" "$out/room_cpu.bin"
if ($LASTEXITCODE) { throw 'Firmware binary extraction failed.' }
$bytes = [IO.File]::ReadAllBytes("$out/room_cpu.bin")
if ($bytes.Length -eq 0 -or $bytes.Length % 4 -or $bytes.Length -gt 1024) {
    throw "Firmware must fit the 256-word ROM. Got $($bytes.Length) bytes."
}
$words = for ($i = 0; $i -lt 1024; $i += 4) {
    if ($i -lt $bytes.Length) { '{0:x8}' -f [BitConverter]::ToUInt32($bytes, $i) }
    else { '00100073' }
}
$words | Set-Content -Encoding Ascii "$out/room_cpu.mem"
Write-Output "Built $($bytes.Length)-byte RV32I firmware into room_cpu.mem."

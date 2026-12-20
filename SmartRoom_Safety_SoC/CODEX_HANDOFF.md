# Resume

Open `SmartRoom/indusync` on `main`. FPGA work is in
`SmartRoom_Safety_SoC/`. From that directory, run `powershell -NoProfile
-ExecutionPolicy Bypass -File .\test.ps1` and then `powershell -NoProfile
-ExecutionPolicy Bypass -File .\build.ps1`. Logs and generated exports are under
`build/`. Gowin implementation reports and bitstreams are under `impl/pnr/`.

The earlier single-byte design is preserved under `baseline/`. The current
flash image is Build C, confirmed by the USB cold-boot test. See [next steps](NEXT_STEPS.md)
for unfinished work and [project status](PROJECT_STATUS.md) for evidence.

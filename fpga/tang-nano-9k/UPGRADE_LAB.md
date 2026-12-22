# Programmable array and durable bench journal

The verified integrated power-on image in `release/indusync-integrated-usb.fs`
is preserved. The programmable array and journal are part of the
temporary USB dashboard release.

## Try it

1. Connect the Tang Nano by USB and close serial viewers.
2. Double-click **Test Matrix and Safe Journal.cmd**. The launcher
   checks the bundled image's checksum, tests it in temporary memory,
   then restores your integrated startup image. The log is in
   **build → upgrade → board.txt**. Synthetic test databases stay in that
   same ignored folder.

The tested USB image uses **8,352 logic resources** and passes setup
and hold timing at **13.5 MHz**. It reuses the existing four DSP
blocks for both array input modes.

## What changed

- The CPU now has **1,024 bytes of program ROM**. A small real instruction
  sequence at byte address **0x200** proves that execution works beyond the
  old 256-byte limit. The USB dashboard build has 128 bytes of scratch RAM.
- The 16 physical compute cells can multiply **two user-supplied 4×4 matrices**
  whose entries are whole numbers from **−8 to 7**. Scores, row winners and
  the row-0 score gap still go through the existing CPU and USB readback.
  The original two-seed mode remains. This programmable arithmetic can
  exercise weights and features for a model. It does not establish
  detection accuracy on real sensors.
- An attendance session can use a random **16-byte key**, provisioned
  write-only over a trusted local USB link. A key can be loaded only
  before the first attendance record and cannot be changed until reset.
  The laptop stores the encrypted key blob with Windows DPAPI for the
  current account. The FPGA keeps its copy in volatile registers.
  Existing synthetic bench tests still use the documented public key
  when no session key is installed.
- In a keyed session, the FPGA holds up further attendance writes until
  the laptop commits the record to its SQLite journal and acknowledges
  that exact sequence. The laptop saves an intention first. If a send
  or acknowledgment is interrupted, the journal can reconcile a known
  pending record after reopening the connection while the FPGA remains
  powered. It refuses to resend an ambiguous intention automatically.
- For room events, the journal can **peek**, save to disk, then acknowledge
  the matching entry. Register `0x0C` counts board queue overwrites. The
  32-entry queue still operates when the host is absent, and events can
  still be lost before they reach the laptop. A crash before the room
  acknowledgment can leave a duplicate in the journal. The counter
  reports queue overwrites, not same-type requests coalesced by the
  scheduler.

## Use your own synthetic inputs

To leave the candidate loaded while you try your own inputs, use PowerShell
in this folder:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Bitstream release/indusync-dashboard-usb.fs
python tools\array_matrix.py auto --matrices tools\example_matrices.json
```

Use a JSON file containing `A` and `B`, each an array of four rows with
four integers per row. Omit the file option to use the included example.

Run `python tools\attendance_vault.py build\attendance.sqlite3` from
the same folder for a new session on a fresh SRAM load. Use practice
messages, not student data, while testing. Type **:events** to save the
room event snapshot and **:quit** to close the serial port. Keep the
printed session ID. Use **--resume SESSION_ID** for the same powered
session and **--verify SESSION_ID** to verify the durable copy without
the FPGA. An uncertain record whose FPGA lost power remains an unresolved
intention. After FPGA reset, begin a new session.
When finished, reload the current integrated release with
`powershell -NoProfile -ExecutionPolicy Bypass -File .\program-cpu.ps1 -Sram -Integrated`.

DPAPI protects the key on the laptop. It does not encrypt traffic on the
USB cable or provide tamper-proof FPGA key storage. The journal verifies
each saved chain. Save a checkpoint with
`--save-checkpoint SESSION_ID --checkpoint PATH` and keep it separately
from the database. Add `--checkpoint PATH` to `--verify SESSION_ID`
to detect truncation through that checkpoint. Keep an independent
backup too. A Windows account
that loses its DPAPI credentials might lose access to its saved keys.
Keep databases and key blobs out of the repository. External ESP32 and
sensor tests are separate from this USB bench test.

# SmartRoom FPGA safety demo

This bench demo uses the Tang Nano 9K USB-C connection, FPGA user button S1,
and six user LEDs. The Gowin project targets `GW1NR-LV9QN88PC6/I5`
(`GW1NR-9C`) and the onboard 27 MHz oscillator.

## Program SRAM

1. Connect the Tang Nano 9K by USB-C. Close any serial terminal using the board's COM port.
2. In Gowin IDE, click **File → Open Project** and open [SmartRoom.gprj](SmartRoom.gprj).
3. In the left **Process** pane, double-click **Programmer**, the last item below **Power Analysis Report**. If **Cable Setting** opens, select the cable used for the blink test and click **Save**. If a **Device Chooser** opens, accept the detected 9K device. If the list is empty, click **Scan Device** (magnifying glass).
4. Select the detected device's row and click the **pencil icon** to open **Device configuration**. Set **Access Mode** to **SRAM Mode**, set **Operation** to **SRAM Program**, and use **…** beside **File name** to select `C:\Users\SARTHIK\OneDrive\Documents\SmartRoom\impl\pnr\SmartRoom.fs`.
5. Click **Save**, then **Program/Configure** on the toolbar. This loads a temporary configuration that lasts until power is removed or the FPGA is reconfigured.

[Sipeed Tang Nano 9K programming screenshots](https://wiki.sipeed.com/hardware/en/tang/Tang-Nano-9K/examples/led.html#download-to-device)

## Operate the demo

Connect to the board's COM port at **115200 baud, 8 data bits, no parity,
1 stop bit, no flow control**. Commands are single ASCII characters.

| Send | Behavior |
| --- | --- |
| `H` | Refresh the watchdog for two seconds. Send every 500 ms during a normal session. |
| `?` | Return one status byte. `E` means emergency latched, `X` means exit latched, `W` means heartbeat missing, and `R` means ready. Status priority is E, X, W, R. |
| `C` | Clear exit and emergency after S1 is released and while the heartbeat is fresh. |

The demo starts with a missing heartbeat. A debounced S1 press latches exit.
Hold S1 for a full second after the 20 ms debounce to latch emergency as well.
Both latches survive button release and heartbeat timeout. S1 maps to FPGA pin 4,
active low. The schematic's legacy signal name contains `S2`, while the switch
reference designator on that circuit is `S1`. [Sipeed schematic](https://dl.sipeed.com/TANG/Nano%209K/2_Schematic/Tang_nano_9K_3674_schematics.pdf#page=2)

| LED | FPGA pin | Illuminates when |
| --- | --- | --- |
| LED1 | 10 | Ready |
| LED2 | 11 | Heartbeat is missing |
| LED3 | 13 | Exit is latched |
| LED4 | 14 | Emergency is latched |
| LED5 | 15 | S1 is debounced as pressed |
| LED6 | 16 | Clock-alive blink, one cycle per second |

## Run the automated board test

1. Leave the board connected and close Gowin Programmer and any serial terminal.
2. Open the SmartRoom folder in File Explorer and double-click **Run SmartRoom Board Test.cmd**.
3. The test finds the COM port when Windows lists exactly one. It checks USB UART, starts a heartbeat, stops it to measure the two-second watchdog, and starts it again to check recovery.
4. When the window prints **ACTION 1**, briefly tap and release **S1**. LED3 should stay on briefly. The test checks the exit latch and clears it before the next prompt.
5. When it prints **ACTION 2**, hold **S1** for about two seconds, then release it. LED4 should stay on while the test checks the emergency latch and its recovery. The test prints its pass count and closes the COM port. LED2 returns after the last heartbeat expires.

After a power cycle, double-click **Load and Test SmartRoom.cmd** to load
SmartRoom into SRAM and start the guided test in one step. Close Gowin
Programmer and any serial terminal first.

The PowerShell equivalent, using the port observed on this laptop, is

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\board-test.ps1 -PortName COM9
```

Add `-SmokeOnly` for the four USB UART and watchdog checks without button prompts. If Windows assigns another port, check **Device Manager → Ports (COM & LPT)** and substitute that number.

## Diagnose a missing UART reply or button response

The bench diagnostic image is `diagnostic\impl\pnr\BoardDiagnostic.fs`. Open
`diagnostic\BoardDiagnostic.gprj` and use the same SRAM programming steps above.
It should show LED4 and LED5 steady with LED6 blinking. Tap each button on its own.
LED2 latches if FPGA pin 4 sees a press, and LED3 latches if pin 3 sees a press.
The PC can probe the diagnostic with

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\board-test.ps1 -PortName COM9 -Diagnostic
```

The script sends `H` for three seconds. Diagnostic LED1 stays on if the FPGA
receives it. The FPGA independently transmits `A`, `B`, `C`, or `D` twice a
second, so the script can check the reverse direction even if `H` never arrives.
Reload `impl\pnr\SmartRoom.fs` into SRAM to return to the regular demo.

## Rebuild and simulate

Run from this folder in Windows PowerShell.

```powershell
& 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\IDE\bin\gw_sh.exe' .\build.tcl
powershell -NoProfile -ExecutionPolicy Bypass -File .\test.ps1
```

Gowin generated `impl/pnr/SmartRoom.fs`. Its post-route timing report shows
82.722 MHz Fmax for the 27 MHz constraint and zero setup or hold violations.
Vivado XSim 2026.1 passed the self-checking testbench. It drives UART at
115200 baud using the 27 MHz clock and uses shortened control timers for
cycle-accurate checks of debounce, hold, and watchdog expiration.

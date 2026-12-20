# Project status

| Work | Evidence |
| --- | --- |
| Earlier LED/UART safety baseline | Seven live checks passed. Flash cold boot recovered without an SRAM download. Four UART/watchdog checks passed after reconnect. |
| Standalone A/B/C revision | Sources and Gowin projects are integrated in this local `indusync` checkout. Build C passed SRAM testing and now boots automatically from embedded flash. See [board acceptance](BOARD_ACCEPTANCE.md). |
| Full CLASSYNC software | Separate classroom firmware, cloud and website retain their own acceptance work. They were outside the standalone FPGA deployment. |
| ESP32-to-FPGA integration | Interface plan and separately compiled bench sender. No wires or new ESP32 firmware have been applied. |
| Full EdgeSoC | [Separate local source and test project](../CLASSYNC_EdgeSoC/PROTOTYPE.md). Gowin rejected its 36,537-resource mapped design against the Tang Nano 9K's 8,640-resource limit. |

The old baseline flash test was 7/7 for its original live checklist and 4/4 for cold boot. Build C now occupies flash.
Those percentages apply only to the named bench checks. The full major project
combines distinct classroom, FPGA, cloud and later milestones with no agreed
project-wide acceptance denominator.

## Requirements and conflicts

The attached A/B/C description is the working source for this milestone.
The cloned `main` has no `documents/` directory or matched seminar report with
Section 4.10. The similarly named local DOCX covers a different topic. The
examined CLASSYNC project references include the README, status notes, hardware
pinout and the v8.2 door firmware directory. The attachment's provisional S1
and S2 swap conflicts with the working board's S1 behavior. The revision follows
the verified S1 pin 4 mapping and the schematic switch designators.

The project folder is local and ready for inspection. The remote repository and
the ESP32-S3 installation are separate from this bench deployment.

The separate EdgeSoC working copy passed 187/187 assertions in eight XSim
suites after simulator compatibility and replay-link fixes. These simulation
results are separate from the Tang Nano board checks.

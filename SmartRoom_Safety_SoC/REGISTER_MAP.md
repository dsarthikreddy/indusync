# Bench registers

| Hex address | Read value |
| --- | --- |
| 00, 01 | ID 0x53524F4D and version 0x00010000 |
| 02, 03 | Mode and output bits |
| 04 | Heartbeat age, qualification count and last value |
| 05 | Sensor flags, temperature and failure |
| 06, 07 | Combined live and sticky faults, saturated fault counter |
| 08, 09 | Event ring pointers and count, UART queue counts |
| 0A, 0B | Bench enable and sticky fault interrupt status |
| 0C–3F | Reserved for control and peripherals |
| 40–FF | Reserved for future CPU integration |

Outputs from low to high are door, fan, lights, egress, emergency, warning,
fail-safe and heartbeat qualified. Events are elapsed milliseconds (four
bytes), event bitmap, 16-bit fault flags, and mode in byte 7. The ring stores
32 volatile records and overwrites the oldest when full.

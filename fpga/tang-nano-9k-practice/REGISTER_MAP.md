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
| 40–4F | Sixteen signed grid results in row-major order |
| 50 | Grid busy and result-ready flags |
| 51–54 | Two fixed-program core checksums, then two instruction counts |
| 55–57 | HMAC state, internal digital loopback results, and bench tag-check state |
| 58, 59 | Upper and lower halves of the 64-bit bench HMAC tag |
| 5A | Class-result marker `0x434C` in bits 31:16, ready in bit 8, four two-bit labels in bits 7:0 |
| 5B | Programmable CPU marker `0x5256` in bits 31:16, LED transitions in bits 15:8, halt in bit 1, LED in bit 0 |
| 5C | Checksum written by the C firmware |

Outputs from low to high are door, fan, lights, egress, emergency, warning,
fail-safe and heartbeat qualified. Events are elapsed milliseconds (four
bytes), event bitmap, 16-bit fault flags, and mode in byte 7. The ring stores
32 volatile records and overwrites the oldest when full.

# Bench UART

115200 baud, 8N1, full duplex. Frame bytes are `A5 01 command length sequence
payload CRClo CRChi`. Payload length is 0–8. CRC-16/CCITT-FALSE covers version
through payload, with polynomial 0x1021, seed 0xFFFF and no final XOR. The
parser drops a partial frame after 20 ms. Responses use the request sequence.

| Command hex | Request | Response |
| --- | --- | --- |
| 01 status | Empty | Output bits in byte 0, mode and flags in byte 2 |
| 02 faults | Empty | Live 16 bits followed by sticky 16 bits |
| 03 event count, 04 mode, 05 outputs | Empty | Four-byte little-endian value |
| 06 pop oldest event | Empty | Eight-byte event |
| 07 read register | Address byte | Four-byte little-endian value |
| 10 heartbeat | Toggle byte 0 or 1 | Empty ACK |
| 11 simulated sample | Flags, degrees C, sensor failure | Empty ACK |
| 12 bench enable | 0 or 1 | Empty ACK |
| 13 recover | Empty | Empty ACK if currently permitted |

ACK is command OR 0x80. NAK is 0xFF followed by one reason byte. Reasons are
1 CRC, 2 length, 3 unknown command, 4 disabled, 5 unavailable, 6 invalid value.
Version and framing errors are recorded locally. Samples and recovery require
bench mode enabled. Sample flags from bit 0 to 7 are authorized entry,
unauthorized entry, exit, occupied, gas, smoke, fire and tamper.
Byte 2 bit 0 is sensor failure. Heartbeat toggles every 100 ms.

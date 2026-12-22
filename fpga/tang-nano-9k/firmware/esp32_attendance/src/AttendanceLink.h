#pragma once
#include <Arduino.h>

// Bench protocol for an already configured ESP32 HardwareSerial connection.
// Use one caller at a time. An unacknowledged append has an unknown outcome.
class AttendanceLink {
public:
    explicit AttendanceLink(Stream &serial) : serial_(serial) {}

    bool enableBench() {
        const uint8_t enabled = 1;
        return exchange(0x12, &enabled, 1, nullptr, 0);
    }

    bool heartbeat() {
        heartbeat_ ^= 1;
        return exchange(0x10, &heartbeat_, 1, nullptr, 0);
    }

    bool recover() { return exchange(0x13, nullptr, 0, nullptr, 0); }

    bool roomStatus(uint8_t &mode, uint8_t &outputs) {
        uint8_t data[4];
        if (!exchange(1, nullptr, 0, data, sizeof(data))) return false;
        mode = data[2] & 7;
        outputs = data[0];
        return true;
    }

    // Returns the committed sequence, or zero if it cannot be confirmed.
    uint32_t append(const uint8_t (&event)[8]) {
        uint32_t previous;
        if (!count(previous) || previous == UINT32_MAX ||
            !exchange(0x15, event, 8, nullptr, 0))
            return 0;
        const uint32_t start = millis();
        do {
            uint32_t cursor;
            if (!count(cursor)) return 0;
            if (cursor == previous + 1) return cursor;
            if (cursor != previous) return 0;
            delay(1);
        } while (uint32_t(millis() - start) < 30);
        return 0;
    }

    bool count(uint32_t &result) {
        return readRegister(0x5d, result);
    }

    // Requires the CPU-array bitstream on the FPGA, including in wired mode.
    bool arrayProbe(uint8_t low, uint8_t high, uint32_t &checksum) {
        uint32_t previous, current;
        if (low > 15 || high > 15 || !readRegister(0x60, previous) ||
            previous >> 16 != 0x4350) return false;
        const uint8_t seed[2] = {low, high};
        if (!exchange(0x16, seed, 2, nullptr, 0)) return false;
        const uint32_t deadline = millis();
        const uint32_t expected = 0x43500000u | ((previous + 1) & 0xffffu);
        do {
            if (!readRegister(0x60, current)) return false;
            if (current == expected) return readRegister(0x5f, checksum);
        } while (uint32_t(millis() - deadline) < 100);
        return false;
    }

private:
    bool readRegister(uint8_t address, uint32_t &result) {
        uint8_t data[4];
        if (!exchange(7, &address, 1, data, sizeof(data))) return false;
        result = uint32_t(data[0]) | (uint32_t(data[1]) << 8) |
                 (uint32_t(data[2]) << 16) | (uint32_t(data[3]) << 24);
        return true;
    }

    Stream &serial_;
    uint8_t sequence_ = 0;
    uint8_t heartbeat_ = 1;

    static uint16_t crc(const uint8_t *data, size_t length) {
        uint16_t value = 0xffff;
        while (length--) {
            value ^= uint16_t(*data++) << 8;
            for (unsigned bit = 0; bit < 8; ++bit)
                value = (value & 0x8000) ? (value << 1) ^ 0x1021 : value << 1;
        }
        return value;
    }

    bool readByte(uint8_t &value, uint32_t start) {
        while (uint32_t(millis() - start) < 100) {
            const int next = serial_.read();
            if (next >= 0) {
                value = uint8_t(next);
                return true;
            }
            delay(1);
        }
        return false;
    }

    bool exchange(uint8_t op, const uint8_t *send, uint8_t length,
                  uint8_t *receive, uint8_t expectedLength) {
        uint8_t out[15] = {0xa5, 1, op, length, ++sequence_};
        for (uint8_t i = 0; i < length; ++i) out[5 + i] = send[i];
        const uint16_t checksum = crc(out + 1, 4 + length);
        out[5 + length] = uint8_t(checksum);
        out[6 + length] = uint8_t(checksum >> 8);
        if (serial_.write(out, 7 + length) != size_t(7 + length)) return false;

        const uint32_t start = millis();
        uint8_t marker, frame[14];
        while (readByte(marker, start)) {
            if (marker != 0xa5) continue;
            for (uint8_t i = 0; i < 4; ++i)
                if (!readByte(frame[i], start)) return false;
            const uint8_t n = frame[2];
            if (n > 8) return false;
            for (uint8_t i = 4; i < 6 + n; ++i)
                if (!readByte(frame[i], start)) return false;
            const uint16_t got = frame[4 + n] | (uint16_t(frame[5 + n]) << 8);
            if (frame[0] != 1 || frame[3] != sequence_ || crc(frame, 4 + n) != got) continue;
            if (frame[1] != (op | 0x80) || n != expectedLength) return false;
            for (uint8_t i = 0; i < n; ++i) receive[i] = frame[4 + i];
            return true;
        }
        return false;
    }
};

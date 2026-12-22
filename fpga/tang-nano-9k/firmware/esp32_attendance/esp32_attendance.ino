#include "src/AttendanceLink.h"

constexpr int FPGA_RX = 39; // ESP32 RX, from Tang pin 26
constexpr int FPGA_TX = 40; // ESP32 TX, to Tang pin 25
HardwareSerial fpgaSerial(1);
AttendanceLink fpga(fpgaSerial);
uint32_t lastBeat, pauseStart, eventCounter;
bool linkUp, paused, timeoutShown;
bool recoveryPending = true;
uint8_t goodBeats;

void printStatus() {
    uint8_t mode, outputs;
    if (!fpga.roomStatus(mode, outputs)) {
        Serial.println("No FPGA status. Check wires and load the ESP32 FPGA image.");
        return;
    }
    Serial.print("FPGA mode ");
    Serial.print(mode);
    Serial.print(mode == 5 ? " (FAILSAFE)" : mode == 2 ? " (NORMAL)" : "");
    Serial.print(", heartbeat ");
    Serial.println(outputs & 0x80 ? "qualified" : "not qualified");
}

void setup() {
    Serial.begin(115200);
    fpgaSerial.begin(115200, SERIAL_8N1, FPGA_RX, FPGA_TX);
    Serial.println("Bench: a = log event, t = test timeout, s = status, x = array probe");
}

void loop() {
    const uint32_t now = millis();
    if (paused && !timeoutShown && now - pauseStart >= 700) {
        printStatus();
        timeoutShown = true;
    }
    if (paused && now - pauseStart >= 1100) {
        paused = false;
        Serial.println("Heartbeat restarted");
    }
    if (!paused && now - lastBeat >= 100) {
        lastBeat = now;
        if (fpga.heartbeat()) {
            if (!linkUp) {
                linkUp = fpga.enableBench();
                if (linkUp) Serial.println("LINK UP: ESP32-S3 <-> Tang Nano 9K");
            }
            if (goodBeats < 5) ++goodBeats;
            if (linkUp && goodBeats == 5) {
                uint8_t mode, outputs;
                if (fpga.roomStatus(mode, outputs)) {
                    // A reset on the FPGA alone can clear bench mode without
                    // making a heartbeat exchange fail on the ESP32.
                    if (mode == 6 || (mode == 5 && (outputs & 0x80))) recoveryPending = true;
                    if (recoveryPending && (outputs & 0x80) &&
                        fpga.enableBench() && fpga.recover()) {
                        recoveryPending = false;
                        printStatus();
                    }
                }
            }
        } else {
            if (linkUp) Serial.println("LINK DOWN: waiting for FPGA");
            linkUp = false;
            recoveryPending = true;
            goodBeats = 0;
        }
    }
    if (!Serial.available()) return;
    const int command = Serial.read();
    if (command == 's') {
        printStatus();
    } else if (command == 't' && linkUp && !paused) {
        paused = true;
        timeoutShown = false;
        recoveryPending = true;
        goodBeats = 0;
        pauseStart = millis();
        Serial.println("Heartbeat paused. Waiting for FPGA watchdog.");
    } else if (command == 'x' && linkUp && !paused) {
        uint32_t checksum;
        if (fpga.enableBench() && fpga.arrayProbe(11, 6, checksum) && checksum == 0x000febb1u)
            Serial.println("ARRAY PASS: CPU read all 16 scores");
        else
            Serial.println("ARRAY NOT CONFIRMED: check the CPU-array FPGA image and wires");
    } else if (command == 'a' && linkUp && !paused) {
        ++eventCounter;
        const uint8_t event[8] = {'E','S','P','3', uint8_t(eventCounter >> 24),
                                 uint8_t(eventCounter >> 16), uint8_t(eventCounter >> 8),
                                 uint8_t(eventCounter)};
        const uint32_t record = fpga.enableBench() ? fpga.append(event) : 0;
        if (record) {
            Serial.print("ATTENDANCE COMMITTED #");
            Serial.println(record);
        } else {
            Serial.println("Append not confirmed. Check link before retrying.");
        }
    }
}

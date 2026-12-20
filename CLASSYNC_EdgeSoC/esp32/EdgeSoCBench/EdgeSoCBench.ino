#include <Arduino.h>
#include <mbedtls/md.h>

// These pins belong to a separate bench ESP32 sketch, never the classroom firmware.
// Set them for your ESP32 carrier and the separate FPGA UART before compiling.
#ifndef EDGESOC_RX_PIN
#define EDGESOC_RX_PIN -1
#endif
#ifndef EDGESOC_TX_PIN
#define EDGESOC_TX_PIN -1
#endif

static HardwareSerial fpgaSerial(1);
static uint8_t nextSequence = 1;
static uint16_t heartbeatCount = 0;
static uint32_t heartbeatAt = 0;
static constexpr size_t maxPayload = 32;
static constexpr uint8_t syncByte = 0xa5;

struct Frame {
  uint8_t header, sequence, length, data[maxPayload];
};

static uint8_t crcByte(uint8_t crc, uint8_t data) {
  crc ^= data;
  for (int i = 0; i < 8; ++i)
    crc = (crc << 1) ^ ((crc & 0x80) ? 7 : 0);
  return crc;
}

static uint8_t sequence() {
  const uint8_t id = nextSequence++;
  if (nextSequence == 0) nextSequence = 1;
  return id;
}

static void send(uint8_t type, uint8_t id, const uint8_t *data, uint8_t length) {
  uint8_t bytes[maxPayload + 5] = {syncByte, uint8_t((type << 4) | 1), id, length};
  if (length != 0) memcpy(bytes + 4, data, length);
  uint8_t crc = 0;
  for (uint8_t i = 1; i < length + 4; ++i) crc = crcByte(crc, bytes[i]);
  bytes[length + 4] = crc;
  fpgaSerial.write(bytes, length + 5);
}

static bool receive(Frame &frame) {
  static uint8_t bytes[maxPayload + 5];
  static uint8_t used = 0;
  static uint32_t lastByte = 0;
  if (used && millis() - lastByte > 20) used = 0;
  while (fpgaSerial.available()) {
    const uint8_t value = fpgaSerial.read();
    if (!used && value != syncByte) continue;
    lastByte = millis();
    bytes[used++] = value;
    if (used == 4 && bytes[3] > maxPayload) used = 0;
    if (used < 4 || used != bytes[3] + 5) continue;
    uint8_t crc = 0;
    for (uint8_t i = 1; i + 1 < used; ++i) crc = crcByte(crc, bytes[i]);
    const bool valid = crc == bytes[used - 1];
    used = 0;
    if (!valid) continue;
    frame.header = bytes[1];
    frame.sequence = bytes[2];
    frame.length = bytes[3];
    memcpy(frame.data, bytes + 4, frame.length);
    return true;
  }
  return false;
}

static void beat() {
  heartbeatAt = millis();
  const size_t heapKb = ESP.getFreeHeap() / 1024;
  const uint8_t data[] = {uint8_t(heartbeatCount >> 8), uint8_t(heartbeatCount),
                          uint8_t(min(heapKb, size_t(255))), 0};
  send(7, sequence(), data, sizeof data);
  ++heartbeatCount;
}

static bool reply(uint8_t id, Frame &out) {
  const uint32_t start = millis();
  while (millis() - start < 200) {
    if (millis() - heartbeatAt >= 100) beat();
    if (receive(out) && out.sequence == id) return true;
    delay(1);
  }
  return false;
}

static bool readRegister(uint8_t address, uint32_t &value) {
  const uint8_t id = sequence();
  send(4, id, &address, 1);
  Frame result;
  if (!reply(id, result) || (result.header >> 4) != 8 || result.length != 4) return false;
  value = 0;
  for (auto i = 0; i < 4; ++i) value = (value << 8) | result.data[i];
  return true;
}

static void put32(uint8_t *bytes, uint32_t value) {
  for (int i = 3; i >= 0; --i) {
    bytes[i] = uint8_t(value);
    value >>= 8;
  }
}

// This bench control writes only the interrupt mask. The caller supplies the
// provisioned key in RAM. It is never printed or built into this sketch.
static bool setInterruptMask(const uint8_t key[32], uint8_t mask) {
  uint32_t session, counter;
  if (!readRegister(0x27, session) || session == 0 ||
      !readRegister(0x28, counter) || counter == UINT32_MAX) return false;
  const uint8_t id = sequence();
  const uint8_t command[] = {4, 0, 0, 0, uint8_t(mask & 0x7f)};
  uint8_t message[15], ticket[12], mac[32];
  put32(message, session);
  put32(message + 4, ++counter);
  message[8] = 5;
  message[9] = id;
  memcpy(message + 10, command, sizeof command);
  const auto *algorithm = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
  if (!algorithm || mbedtls_md_hmac(algorithm, key, 32, message, sizeof message, mac)) return false;
  put32(ticket, counter);
  memcpy(ticket + 4, mac, 8);
  send(13, 0, ticket, sizeof ticket);
  send(5, id, command, sizeof command);
  Frame result;
  return reply(id, result) && (result.header >> 4) == 9;
}

static int nibble(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

void setup() {
  Serial.begin(115200);
  if (EDGESOC_RX_PIN < 0 || EDGESOC_TX_PIN < 0) return;
  fpgaSerial.begin(115200, SERIAL_8N1, EDGESOC_RX_PIN, EDGESOC_TX_PIN);
  Serial.println("EdgeSoC bench ready. Type id or mask <64 hex key digits>.");
}

void loop() {
  if (EDGESOC_RX_PIN < 0 || EDGESOC_TX_PIN < 0) {
    delay(2000);
    Serial.println("Set the separate bench UART pins before wiring and running this sketch.");
    return;
  }
  if (millis() - heartbeatAt >= 100) beat();
  Frame event;
  if (receive(event) && (event.header >> 4) == 11 && event.length)
    Serial.printf("Room event %u\n", event.data[0]);

  static char line[72];
  static size_t count = 0;
  static bool overlong = false;
  while (Serial.available()) {
    const char c = Serial.read();
    if (c == '\r') continue;
    if (c != '\n') {
      if (count + 1 < sizeof line) line[count++] = c;
      else overlong = true;
      continue;
    }
    line[count] = 0;
    if (!overlong && strcmp(line, "id") == 0) {
      uint32_t id;
      if (readRegister(0, id)) Serial.printf("ID %08lX\n", static_cast<unsigned long>(id));
      else Serial.println("No valid register reply.");
    } else if (!overlong && count == 69 && strncmp(line, "mask ", 5) == 0) {
      uint8_t key[32] = {};
      bool valid = true;
      for (size_t i = 0; i < sizeof key; ++i) {
        const int hi = nibble(line[5 + 2 * i]), lo = nibble(line[6 + 2 * i]);
        if (hi < 0 || lo < 0) { valid = false; break; }
        key[i] = uint8_t(16 * hi + lo);
      }
      memset(line, 0, sizeof line);
      Serial.println(valid && setInterruptMask(key, 0x7f) ? "Signed mask accepted." : "Signed mask failed.");
      volatile uint8_t *wipe = key;
      for (size_t i = 0; i < sizeof key; ++i) wipe[i] = 0;
    }
    memset(line, 0, sizeof line);
    count = 0;
    overlong = false;
  }
}

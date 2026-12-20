#include <stdint.h>

#define ROOM ((volatile uint32_t *)0x100u)
#define SCORES ((volatile uint32_t *)0x140u)

// Entry point at ROM address zero. The firmware has no stack dependencies.
void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    uint32_t led = 0;
    uint32_t ticks = 0;
    uint32_t processed = 0;
    for (;;) {
        const uint32_t sample = ROOM[0];
        ROOM[2] = (sample ^ 0x5a5a1234u) + 7u;
        const uint32_t request = ROOM[4];
        if (request != processed) {
            processed = request;
            ROOM[5] = request;
            while ((ROOM[5] & 3u) != 2u) {}
            uint32_t digest = 0;
            for (unsigned int i = 0; i < 16; ++i)
                digest = ((digest << 1) | (digest >> 31)) ^ SCORES[i];
            ROOM[6] = digest;
            ROOM[7] = request;
        }
        if (++ticks == 1024u) {
            ticks = 0;
            led ^= 1u;
            ROOM[1] = led;
        }
        for (uint32_t delay = 0; delay < 1024u; ++delay)
            __asm__ volatile ("" : : "r"(delay));
    }
}

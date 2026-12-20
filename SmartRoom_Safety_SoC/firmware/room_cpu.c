#include <stdint.h>

#define ROOM ((volatile uint32_t *)0x100u)

// Entry point at ROM address zero. The firmware has no stack dependencies.
void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    uint32_t led = 0;
    uint32_t ticks = 0;
    for (;;) {
        const uint32_t sample = ROOM[0];
        ROOM[2] = (sample ^ 0x5a5a1234u) + 7u;
        if (++ticks == 1024u) {
            ticks = 0;
            led ^= 1u;
            ROOM[1] = led;
        }
        for (uint32_t delay = 0; delay < 1024u; ++delay)
            __asm__ volatile ("" : : "r"(delay));
    }
}

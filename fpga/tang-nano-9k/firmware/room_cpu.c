#include <stdint.h>

#define ROOM ((volatile uint32_t *)0x100u)
#define SCORES ((volatile uint32_t *)0x140u)

// Entry point at ROM address zero. The firmware has no stack dependencies.
void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    uint32_t processed = 0;
    uint32_t prior_sample = 0;
    for (;;) {
        const uint32_t sample = ROOM[9];
        if (sample != prior_sample) {
            ROOM[10] = sample;
            prior_sample = sample;
        }
        ROOM[2] = ((sample & 0xffffffu) ^ 0x5a5a1234u) + 7u;
        ROOM[1] = ROOM[8];
        ROOM[12] = ROOM[10];
        ROOM[13] = ROOM[11];
        const uint32_t request = ROOM[4];
        if (request != processed) {
            processed = request;
            ROOM[5] = request;
            while ((ROOM[5] & 3u) != 2u) {}
            uint32_t digest = 0;
            int32_t leader = -2048, runner_up = -2048;
            for (unsigned int i = 0; i < 16; ++i) {
                const uint32_t score = SCORES[i];
                digest = ((digest << 1) | (digest >> 31)) ^ score;
                if (i < 4) {
                    const int32_t signed_score = (int32_t)score;
                    if (signed_score > leader) {
                        runner_up = leader;
                        leader = signed_score;
                    } else if (signed_score > runner_up) {
                        runner_up = signed_score;
                    }
                }
            }
            ROOM[14] = (uint32_t)(leader - runner_up);
            ROOM[6] = digest;
            ROOM[7] = request;
        }
    }
}

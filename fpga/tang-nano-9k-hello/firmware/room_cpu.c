#define UART (*(volatile unsigned int *)0x100u)
#define LED  (*(volatile unsigned int *)0x104u)

void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    unsigned int led = 0;
    for (;;) {
        led ^= 1u;
        LED = led;
        unsigned int bytes = 0x6c6c6548u;  /* H e l l */
        for (unsigned int i = 0; i < 7; ++i) {
            if (i == 4)
                bytes = 0x000a0d6fu;      /* o CR LF */
            while (UART & 1u) {
            }
            UART = bytes & 255u;
            bytes >>= 8;
        }
        for (unsigned int delay = 0; delay < 1600000u; ++delay)
            __asm__ volatile ("" : : "r"(delay));
    }
}

#define UART (*(volatile unsigned int *)0x100u)
#define LED (*(volatile unsigned int *)0x104u)
void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    unsigned int count = 0;
    for (;;) {
        LED = count;
        unsigned int readback = LED;
        unsigned int line = (0x0a0d0000u | (('0' + readback / 16u)) |
                           ((readback % 16u < 10u ? '0' + readback % 16u
                                                  : 'A' + readback % 16u - 10u) << 8));
        for (unsigned int i = 0; i < 4; ++i) {
            while (UART & 1u) {}
            UART = line & 255u;
            line >>= 8;
        }
        for (unsigned int i = 0; i < 1800000u; ++i)
            __asm__ volatile ("" : : "r"(i));
        count = (count + 1u) & 63u;
    }
}

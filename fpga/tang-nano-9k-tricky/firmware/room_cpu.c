#define UART (*(volatile unsigned int *)0x100u)
#define LED (*(volatile unsigned int *)0x104u)
void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    unsigned int passed, a, b, c;
    __asm__ volatile(
        "addi %[a], zero, -1\n"
        "slti %[b], %[a], 0\n"
        "addi %[c], %[a], 1\n"
        "sltiu %[c], %[c], 1\n"
        "and %[result], %[b], %[c]\n"
        "addi %[c], zero, 1\n"
        "sltu %[b], %[c], %[a]\n"
        "slt %[c], %[c], %[a]\n"
        "xori %[c], %[c], 1\n"
        "and %[b], %[b], %[c]\n"
        "slli %[b], %[b], 1\n"
        "or %[result], %[result], %[b]\n"
        "li %[a], 0x80\n"
        "sw %[a], 0(zero)\n"
        "lb %[b], 0(zero)\n"
        "lbu %[c], 0(zero)\n"
        "addi %[b], %[b], 128\n"
        "xor %[c], %[c], %[a]\n"
        "or %[b], %[b], %[c]\n"
        "sltiu %[b], %[b], 1\n"
        "slli %[b], %[b], 2\n"
        "or %[result], %[result], %[b]\n"
        : [result] "=&r"(passed), [a] "=&r"(a), [b] "=&r"(b), [c] "=&r"(c)
        : : "memory");
    LED = passed == 7;
    for (;;) {
        unsigned int bytes = 0x54534554u;
        for (unsigned int i = 0; i < 8; ++i) {
            if (i == 4)
                bytes = 0x0a0d003au | ((48u + passed) << 8);
            while (UART & 1u) {}
            UART = bytes & 255u;
            bytes >>= 8;
        }
        for (unsigned int i = 0; i < 1000000u; ++i)
            __asm__ volatile ("" : : "r"(i));
    }
}

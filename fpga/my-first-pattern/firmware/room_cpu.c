void __attribute__((section(".text.start"), noreturn)) room_start(void)
{
    for (;;) {
        __asm__ volatile (
            "addi t3, zero, 0x104\n" // Address of the LEDs

            "addi t0, zero, 3\n"     // Register t0 = 3
            "sw   t0, 0(t3)\n"      // Show 3
            "jal  t5, 1f\n"

            "addi t1, zero, 5\n"     // Register t1 = 5
            "sw   t1, 0(t3)\n"      // Show 5
            "jal  t5, 1f\n"

            "add  t2, t0, t1\n"     // ALU adds 3 + 5 into t2
            "sw   t2, 0(t3)\n"      // Show 8
            "jal  t5, 1f\n"
            "j    3f\n"

            "1: li t4, 5000000\n"   // Delay so you can see each value
            "2: addi t4, t4, -1\n"
            "bnez t4, 2b\n"
            "jalr zero, 0(t5)\n"   // Return to the next step

            "3:\n"
            ::: "t0", "t1", "t2", "t3", "t4", "t5", "memory"
        );
    }
}
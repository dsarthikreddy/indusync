void __attribute__((naked, section(".text.start"), noreturn)) room_start(void)
{
    __asm__ volatile(
        // t0 holds one PASS bit per test. t1 and t2 are our inputs.
        "li t0, 0\n"
        "li t1, 6\n"
        "li t2, 3\n"

        // Compare an answer in t3 with the expected number.
        ".macro check answer, bit\n"
        "  li t4, \\answer\n"
        "  bne t3, t4, 1f\n"
        "  ori t0, t0, \\bit\n"
        "1:\n"
        ".endm\n"

        "add t3, t1, t2\n"       "check 9, 1\n"
        "sub t3, t1, t2\n"       "check 3, 2\n"
        "and t3, t1, t2\n"       "check 2, 4\n"
        "or  t3, t1, t2\n"       "check 7, 8\n"
        "slli t3, t2, 2\n"       "check 12, 16\n"

        // Check store by overwriting a byte in scratch RAM.
        "sw zero, 0(zero)\n"
        "sb t1, 1(zero)\n"
        "lw t3, 0(zero)\n"       "check 1536, 32\n"

        // Check load by reading that single byte back.
        "lbu t3, 1(zero)\n"      "check 6, 64\n"

        // A taken branch and a jump must skip their respective writes.
        "li t3, 1\n"
        "beq t1, t1, 2f\n"
        "li t3, 0\n"
        "2: check 1, 128\n"

        "li t3, 1\n"
        "jal zero, 3f\n"
        "li t3, 0\n"
        "3: check 1, 256\n"

        // Try to make x0 equal 99, then read it back.
        "addi zero, zero, 99\n"
        "addi t3, zero, 0\n"     "check 0, 512\n"

        // Publish the result where the laptop can read it over USB.
        "ori t0, t0, 1024\n"
        "sw t0, 264(zero)\n"
        "4: jal zero, 4b\n"
    );
}
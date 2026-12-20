    .section .text
    .globl _start
    .macro expect reg, value
        li t6, \value
        bne \reg, t6, fail
    .endm
_start:
    addi zero, zero, 99
    expect zero, 0
    li t0, -8
    li t1, 3
    add t2, t0, t1
    expect t2, -5
    sub t2, t1, t0
    expect t2, 11
    slt t2, t0, t1
    expect t2, 1
    sltu t2, t0, t1
    expect t2, 0
    slti t2, t0, -7
    expect t2, 1
    sltiu t2, t0, -7
    expect t2, 1
    sll t2, t1, t1
    expect t2, 24
    slli t2, t1, 31
    expect t2, 0x80000000
    srl t2, t0, t1
    expect t2, 0x1fffffff
    srli t2, t0, 31
    expect t2, 1
    sra t2, t0, t1
    expect t2, -1
    srai t2, t0, 1
    expect t2, -4
    xor t2, t0, t1
    expect t2, -5
    xori t2, t0, -1
    expect t2, 7
    or t2, t0, t1
    expect t2, -5
    ori t2, t1, 4
    expect t2, 7
    and t2, t0, t1
    expect t2, 0
    andi t2, t0, 15
    expect t2, 8

    lui t2, 0x12345
    expect t2, 0x12345000
pc_here:
    auipc t2, 0
    lla t3, pc_here
    bne t2, t3, fail
    beq t0, t0, 1f
    j fail
1:  bne t0, t1, 1f
    j fail
1:  blt t0, t1, 1f
    j fail
1:  bge t1, t0, 1f
    j fail
1:  bltu t1, t0, 1f
    j fail
1:  bgeu t0, t1, 1f
    j fail
1:  blt t1, t0, fail
    jal ra, call_target
return_here:
    j test_memory
call_target:
    lla t2, return_here
    bne ra, t2, fail
    addi ra, ra, 1
    jalr zero, 0(ra)
    j fail

test_memory:
    li t2, 0x800180ff
    sw t2, 0(zero)
    lw t3, 0(zero)
    bne t2, t3, fail
    lb t3, 0(zero)
    expect t3, -1
    lbu t3, 1(zero)
    expect t3, 128
    lh t3, 2(zero)
    expect t3, -32767
    lhu t3, 2(zero)
    expect t3, 32769
    li t3, 0x1234
    sh t3, 2(zero)
    sb t1, 1(zero)
    lw t3, 0(zero)
    expect t3, 0x123403ff
    fence
    li t3, 0x52563332
    sw t3, 4(zero)
    # This misaligned store must halt without producing any write.
    sw t3, 1(zero)
    j fail
fail:
    sw zero, 4(zero)
    ebreak

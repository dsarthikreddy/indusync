# selftest.S - checks every supported instruction; results stored at RAM words 128.. ; halts with 'jal x0, 0'
    li   t0, 0x12345678
    li   t1, -7
    add  t2, t0, t1
    sw   t2, 512(x0)
    sub  t2, t1, t0
    sw   t2, 516(x0)
    xor  t2, t0, t1
    sw   t2, 520(x0)
    or   t2, t0, t1
    sw   t2, 524(x0)
    and  t2, t0, t1
    sw   t2, 528(x0)
    slt  t2, t1, t0
    sw   t2, 532(x0)
    sltu t2, t1, t0
    sw   t2, 536(x0)
    li   t3, 5
    sll  t2, t0, t3
    sw   t2, 540(x0)
    srl  t2, t1, t3
    sw   t2, 544(x0)
    sra  t2, t1, t3
    sw   t2, 548(x0)
    slli t2, t0, 3
    sw   t2, 552(x0)
    srli t2, t1, 28
    sw   t2, 556(x0)
    srai t2, t1, 1
    sw   t2, 560(x0)
    xori t2, t0, -1
    sw   t2, 564(x0)
    andi t2, t0, 0x0F0
    sw   t2, 568(x0)
    ori  t2, t0, 7
    sw   t2, 572(x0)
    slti t2, t1, -6
    sw   t2, 576(x0)
    sltiu t2, t1, 5
    sw   t2, 580(x0)
    auipc t2, 1
    sw   t2, 584(x0)
    lw   t4, 512(x0)
    sw   t4, 588(x0)
    li   s1, 0
    li   s2, 10
loop:
    addi s1, s1, 3
    addi s2, s2, -1
    bne  s2, x0, loop
    sw   s1, 592(x0)
    li   s3, 0
    blt  t1, t0, b1
    addi s3, s3, 1
b1: bge  t0, t1, b2
    addi s3, s3, 2
b2: bltu t0, t1, b3
    addi s3, s3, 4
b3: bgeu t1, t0, b4
    addi s3, s3, 8
b4: beq  t0, t0, b5
    addi s3, s3, 16
b5: sw   s3, 596(x0)
    jal  ra, func
    sw   a0, 600(x0)
    sw   ra, 604(x0)
done:
    jal  x0, done
func:
    li   a0, 99
    jalr x0, 0(ra)

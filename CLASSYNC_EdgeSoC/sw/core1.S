# core1.S - WORKER core. Sleeps in a heartbeat loop; a mailbox interrupt gives it a hashing job.
# It locks the accelerator (spinlock), runs CPU -> FPGA SHA-256 accelerator -> CPU, stores the digest, replies by mailbox.
    j    main
.org 0x10
irq:
    lui  a0, 1
    lw   a1, 12(a0)               # pop mailbox 1 = job address (word index)
lk: lw   a2, 4(a0)
    bne  a2, x0, lk               # spinlock
    sw   a1, 36(a0)
    li   a2, 1
    sw   a2, 40(a0)               # start accelerator
pw: lw   a2, 40(a0)
    andi a2, a2, 2
    bne  a2, x0, pw
    lw   a2, 64(a0)
    sw   a2, 320(x0)
    lw   a2, 68(a0)
    sw   a2, 324(x0)
    lw   a2, 72(a0)
    sw   a2, 328(x0)
    lw   a2, 76(a0)
    sw   a2, 332(x0)
    lw   a2, 80(a0)
    sw   a2, 336(x0)
    lw   a2, 84(a0)
    sw   a2, 340(x0)
    lw   a2, 88(a0)
    sw   a2, 344(x0)
    lw   a2, 92(a0)
    sw   a2, 348(x0)
    sw   x0, 4(a0)                # release lock
    li   a2, 1
    sw   a2, 8(a0)                # mailbox 0 <- done = interrupt to the manager
    mret
main:
    lui  s0, 1
    li   t0, 1
    sw   t0, 20(s0)               # enable my interrupt
idle:
    sw   t0, 28(s0)               # heartbeat
    j    idle

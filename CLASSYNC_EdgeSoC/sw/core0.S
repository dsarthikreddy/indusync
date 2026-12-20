# core0.S - MANAGER core. Collects room events, every 8 events gets them sealed into the hash chain.
# If the worker core is alive it sends the job by mailbox (+interrupt); if the worker died, it does the job itself
# with the SHA accelerator (workload migration). Publishes the latest seal + count for the ESP32 / cloud.
# RAM: words 64-71 chain digest | 72-79 events | 80-87 job result | word 10 'job done' flag.  (a0/a1 = interrupt only)
    j    main
.org 0x10
irq:                              # mailbox 0 interrupt: worker finished
    lui  a0, 1
    lw   a1, 8(a0)                # pop mailbox 0
    li   a1, 1
    sw   a1, 40(x0)               # flag = 1
    mret
main:
    lui  s0, 1                    # MMIO base 0x1000
    li   t0, 1
    sw   t0, 20(s0)               # enable my interrupt
    li   s1, 0                    # events collected
    li   s2, 0                    # blocks sealed
loop:
    sw   s2, 28(s0)               # heartbeat
    lw   t0, 48(s0)               # pop event
    bge  t0, x0, loop             # bit31 = 0 -> nothing waiting
    andi t0, t0, 255
    slli t1, s1, 2
    sw   t0, 288(t1)              # events[s1]
    addi s1, s1, 1
    li   t2, 8
    bne  s1, t2, loop
    li   s1, 0
    lw   t0, 32(s0)               # who is alive?
    andi t0, t0, 2
    beq  t0, x0, self
    sw   x0, 40(x0)               # flag = 0
    li   t1, 64
    sw   t1, 12(s0)               # mailbox 1 <- job (block at word 64) = interrupt to the worker
wait:
    sw   s2, 28(s0)               # keep my heartbeat while waiting
    lw   t0, 40(x0)
    bne  t0, x0, publish
    lw   t3, 32(s0)
    andi t3, t3, 2
    bne  t3, x0, wait
self:                             # worker dead -> do it myself
    lw   t0, 4(s0)
    bne  t0, x0, self             # spinlock
    li   t1, 64
    sw   t1, 36(s0)
    li   t1, 1
    sw   t1, 40(s0)               # start accelerator
pw: lw   t0, 40(s0)
    andi t0, t0, 2
    bne  t0, x0, pw
    lw   t0, 64(s0)
    sw   t0, 320(x0)
    lw   t0, 68(s0)
    sw   t0, 324(x0)
    lw   t0, 72(s0)
    sw   t0, 328(x0)
    lw   t0, 76(s0)
    sw   t0, 332(x0)
    lw   t0, 80(s0)
    sw   t0, 336(x0)
    lw   t0, 84(s0)
    sw   t0, 340(x0)
    lw   t0, 88(s0)
    sw   t0, 344(x0)
    lw   t0, 92(s0)
    sw   t0, 348(x0)
    sw   x0, 4(s0)                # release lock
publish:                          # result -> chain, publish seal
    lw   t0, 320(x0)
    sw   t0, 256(x0)
    sw   t0, 56(s0)               # SEAL = first word of the new digest
    lw   t0, 324(x0)
    sw   t0, 260(x0)
    lw   t0, 328(x0)
    sw   t0, 264(x0)
    lw   t0, 332(x0)
    sw   t0, 268(x0)
    lw   t0, 336(x0)
    sw   t0, 272(x0)
    lw   t0, 340(x0)
    sw   t0, 276(x0)
    lw   t0, 344(x0)
    sw   t0, 280(x0)
    lw   t0, 348(x0)
    sw   t0, 284(x0)
    addi s2, s2, 1
    sw   s2, 60(s0)               # SEAL_COUNT
    j    loop

/* Native peripheral pad exercise by the real performance hart.
 * The external fixture supplies serial peers and checks DMEM results.
 *
 * hart boot -> issue UART/SPI/QSPI/I2C/GPIO/PWM/timer/USB transactions
 *           -> peers sample physical-facing digital pins -> DMEM signatures
 * A passing software signature is not analog/electrical pad qualification.
 */
    .section .text.start,"ax",@progbits
    .globl _start
_start:
    li s0, 0x20004000

    /* USB is deliberately disabled at reset; enable the native engine. */
    li t0, 0x40040800
    li t1, 1
    sw t1, 0(t0)

    /* Three simultaneous UART 8N1 transmit/receive engines. */
    li s1, 0x40010000
    li s2, 3
    li t0, 8192
1:  sw t0, 4(s1)
    li t1, 3
    sw t1, 0(s1)
    li t1, 1
    sw t1, 8(s1)
    addi s1, s1, 256
    addi s2, s2, -1
    bnez s2, 1b
    li s1, 0x40010000
    li t1, 0x51
    sw t1, 12(s1)
    li t1, 0x52
    sw t1, 268(s1)
    li t1, 0x53
    sw t1, 524(s1)
    li s2, 3
    addi s3, s0, 16
2:  lw t0, 20(s1)
    andi t0, t0, 2
    beqz t0, 2b
    lw t0, 16(s1)
    sw t0, 0(s3)
    addi s1, s1, 256
    addi s3, s3, 4
    addi s2, s2, -1
    bnez s2, 2b

    /* Dedicated GPIO direction/data; physical inputs are independently driven. */
    li s1, 0x40012000
    li t0, 5
    sw t0, 0(s1)
    li t0, 7
    sw t0, 4(s1)
    lw t0, 8(s1)
    sw t0, 0(s0)
    li t0, 40
10: addi t0, t0, -1
    bnez t0, 10b
    lw t0, 8(s1)
    sw t0, 12(s0)

    /* Both SPI host chip selects, one byte each, mode 0. */
    li s1, 0x40010300
    li t0, 3
    sw t0, 4(s1)
    li t0, 1
    sw t0, 8(s1)
    sw t0, 0(s1)
    sw t0, 12(s1)
    li t0, 0x96
    sw t0, 16(s1)
    li t0, 2
    sw t0, 12(s1)
3:  lw t0, 24(s1)
    andi t0, t0, 2
    beqz t0, 3b
    lw t0, 20(s1)
    sw t0, 4(s0)
    li t0, 4
    sw t0, 12(s1)              /* pop first RX byte */
    li t0, 5
    sw t0, 0(s1)
    li t0, 1
    sw t0, 12(s1)              /* apply second CS */
    li t0, 0x69
    sw t0, 16(s1)
    li t0, 2
    sw t0, 12(s1)
4:  lw t0, 24(s1)
    andi t0, t0, 2
    beqz t0, 4b
    lw t0, 20(s1)
    sw t0, 8(s0)

    /* Start all nine PWM channels; keep them running for observation. */
    li s1, 0x40030000
    li t0, 511
    sw t0, 4(s1)               /* acknowledge initial watchdog-safe break */
    addi s2, s1, 64
    addi s3, s1, 192
    li s4, 9
    li t0, 7
    li t1, 4
5:  sw t0, 0(s2)
    sw t1, 0(s3)
    addi s2, s2, 4
    addi s3, s3, 4
    addi s4, s4, -1
    bnez s4, 5b
    li t0, 511
    sw t0, 0(s1)
    lw t0, 8(s1)
    sw t0, 32(s0)
    lw t0, 16(s1)
    sw t0, 36(s0)
    lw t0, 64(s1)
    sw t0, 40(s0)
    lw t0, 192(s1)
    sw t0, 44(s0)

    /* Four future compare deadlines, each driving its dedicated pad. */
    li s1, 0x40012100
    li t0, 1
    sw t0, 0(s1)
    lw t0, 12(s1)
    addi t0, t0, 500
    li t1, 7
    li s2, 0
6:  add t2, s1, s2
    sw t1, 32(t2)
    sw t0, 64(t2)
    addi s2, s2, 4
    li t2, 16
    bne s2, t2, 6b
    li t0, 15
    sw t0, 8(s1)

    /* Switch each compare pad to input capture. The peer holds channels
     * 1/3 high and 0/2 low until the marker, then reverses all four.
     * Record time bounds and captured values for an external oracle. */
18: lw t0, 16(s1)
    andi t0, t0, 15
    li t1, 15
    bne t0, t1, 18b
    li t0, 15
    sw t0, 16(s1)              /* clear compare pending before capture */
    li t0, 1
    li t1, 2
    sw t0, 32(s1)
    sw t1, 36(s1)
    sw t0, 40(s1)
    sw t1, 44(s1)
    li t0, 15
    sw t0, 8(s1)
    lw t0, 12(s1)
    sw t0, 96(s0)
    li t0, 0x43415054
    sw t0, 76(s0)
17: lw t0, 16(s1)
    andi t0, t0, 15
    li t1, 15
    bne t0, t1, 17b
    lw t0, 12(s1)
    sw t0, 100(s0)
    lw t0, 96(s1)
    sw t0, 80(s0)
    lw t0, 100(s1)
    sw t0, 84(s0)
    lw t0, 104(s1)
    sw t0, 88(s0)
    lw t0, 108(s1)
    sw t0, 92(s0)

    /* I2C host issues a start and address byte to the external peer. */
    li s1, 0x40010400
    li t0, 1
    sw t0, 0(s1)
    li t0, 32
    sw t0, 12(s1)
    li t0, 0xa6
    sw t0, 16(s1)
    li t0, 1
    sw t0, 12(s1)
7:  lw t0, 24(s1)
    andi t0, t0, 1
    bnez t0, 7b
    li t0, 2
    sw t0, 12(s1)
8:  lw t0, 24(s1)
    andi t0, t0, 1
    bnez t0, 8b
    lw t0, 24(s1)
    sw t0, 48(s0)              /* peer ACK status */
    li t0, 4
    sw t0, 12(s1)              /* receive one byte, NACK */
11: lw t0, 24(s1)
    andi t0, t0, 1
    bnez t0, 11b
    lw t0, 20(s1)
    sw t0, 52(s0)
    li t0, 8
    sw t0, 12(s1)

    /* Disable XIP while executing from SRAM, then issue raw quad TX/RX
     * on each dedicated QSPI select. The peer checks the symbol stream. */
    li s1, 0x40013000
    li t0, 0x306
    sw t0, 0x100(s1)
    li t0, 0x58495021
    sw t0, 0x108(s1)
12: lw t0, 0x10c(s1)
    andi t0, t0, 1
    bnez t0, 12b
    li t0, 0x51535049
    sw t0, 56(s0)              /* arm the independent QSPI pad oracle */
    li s2, 0
13: li t0, 0x220              /* two-byte quad TX */
    or t0, t0, s2
    sw t0, 0(s1)
    li t0, 0x32
    sw t0, 8(s1)
    li t0, 0x1234
    beqz s2, 14f
    li t0, 0x69a5
14: sw t0, 16(s1)
    li t0, 3
    sw t0, 32(s1)
    li t0, 0x51535049
    sw t0, 20(s1)
15: lw t0, 32(s1)
    andi t0, t0, 1
    beqz t0, 15b
    li t0, 0x2a0              /* two-byte quad RX */
    or t0, t0, s2
    sw t0, 0(s1)
    li t0, 0x6b
    sw t0, 8(s1)
    li t0, 3
    sw t0, 32(s1)
    li t0, 0x51535049
    sw t0, 20(s1)
16: lw t0, 32(s1)
    andi t0, t0, 1
    beqz t0, 16b
    lw t0, 24(s1)
    slli t1, s2, 2
    add t1, s0, t1
    sw t0, 64(t1)
    addi s2, s2, 1
    li t0, 2
    bne s2, t0, 13b

    li t0, 0x600dface
    sw t0, 60(s0)
9:  wfi
    j 9b

    .section .data,"aw",@progbits
    .word 0

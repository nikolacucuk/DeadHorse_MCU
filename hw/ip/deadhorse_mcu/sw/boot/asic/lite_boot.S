/* Trusted lite bootstrap and main-service QSPI re-handoff.
 *
 * POR image -> poll main/owner status -> wait QSPI idle -> keyed owner request
 *           -> poll synchronized owner -> sleep/retry across reset races
 *
 * AON status 0x40000310 is lite-read-only: bit0 main service ready,
 * bit1 QSPI owner is performance. WFI wakes on that ownership being lost.
 * The native QSPI owner check and keyed transfer remain unchanged.
 */
    .section .text.start,"ax",@progbits
    .option norvc
    .globl _start
_start:
    /* A bus error during a reset race retries the status-driven path. MIE
     * stays clear: MEIE wakes WFI without entering an interrupt handler. */
    la t0, poll_owner
    csrw mtvec, t0
    li t0, 0x800
    csrw mie, t0
poll_owner:
    li t0, 0x40000310
    lw t1, 0(t0)
    andi t2, t1, 1
    beqz t2, sleep
    andi t2, t1, 2
    bnez t2, sleep

    /* Owner is lite. Wait for idle, then make the native keyed handoff. */
    lui t0, 0x40013
wait_idle:
    lw t1, 0x1c(t0)
    andi t1, t1, 15
    bnez t1, wait_idle
    li t1, 0x4f574e01
    sw t1, 0x24(t0)
    li t0, 0x40000304
    li t1, 0x50455246
    sw t1, 0(t0)

    /* Wait for synchronized ownership before trying again. A bounded wait
     * also retries if main service resets during the ownership transfer. */
    li t2, 256
wait_owner:
    li t0, 0x40000310
    lw t1, 0(t0)
    andi t1, t1, 2
    bnez t1, sleep
    addi t2, t2, -1
    bnez t2, wait_owner
    j poll_owner
sleep:
    wfi
    j poll_owner

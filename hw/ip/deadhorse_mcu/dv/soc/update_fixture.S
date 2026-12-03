/* Real Ibex program: reject an early native DMA IMEM write, then arm update.
 * The test drives UART0 RX; no testbench forces the update controller.
 *
 * early unauthorized DMA -> expect error -> refill RX -> CPU-private arm
 *                         -> CPU sleeps while reset-held native RX DMA runs
 * The ROM later validates complete SRAM readback; fixture completion alone
 * does not authorize restart or turn a CRC into image authentication.
 */
    .section .text.start,"ax",@progbits
    .globl _start
_start:
    li s0, 0x40010000
    li t0, 2
    sw t0, 0(s0)               /* enable UART RX */
    li t0, 8192
    sw t0, 4(s0)
    li t0, 1
    sw t0, 8(s0)               /* apply settings */

    li s1, 0x40011000
    li t0, 0x20000000
    sw t0, 0x20(s1)
    li t0, 1
    sw t0, 0x30(s1)            /* one byte */
    sw t0, 0x40(s1)            /* UART0 RX endpoint */
    li s2, 0x20004000
    sw t0, 0(s2)               /* fixture marker: send early byte */
    sw t0, 0(s1)               /* ordinary DMA start */
1:  lw t0, 0x0c(s1)
    andi t1, t0, 0x10          /* channel zero error */
    beqz t1, 1b
    li t0, 0xffff
    sw t0, 0x0c(s1)
    li t0, 8
    sw t0, 8(s0)               /* rejected DMA leaves source byte in RX FIFO */
    li t0, 2
    sw t0, 0(s2)               /* marker included in staged full-bank CRC */

    li s3, 0x40000500
    li t0, 0x20000000
    sw t0, 4(s3)               /* destination */
    li t0, 16384
    sw t0, 8(s3)               /* entire IMEM */
    li t0, 1
    sw t0, 12(s3)              /* UART0 RX */
    li t0, 0xfd74d2c5
    sw t0, 16(s3)              /* CRC32 of staged IMEM + current DMEM */
    li t0, 0x20000000
    sw t0, 20(s3)              /* validated entry */
    li t0, 0x55504454
    sw t0, 24(s3)              /* arm; CPU is subsequently reset */
2:  wfi
    j 2b

    .section .data,"aw",@progbits
    .word 0

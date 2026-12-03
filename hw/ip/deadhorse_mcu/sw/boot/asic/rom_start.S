/* Stackless copy and CRC pass; all source bounds were validated in C.
 * CRC mismatch restarts C with the next slot and a fresh DMEM stack.
 *
 * validated candidate -> copy without stack -> CRC + zero-fill -> fence.i
 *                     -> ROM-only seal -> entry
 *                     -> copy-time mismatch -> next candidate
 */
    .section .text.start,"ax",@progbits
    .globl _start
_start:
    la t0, boot_trap
    csrw mtvec, t0
    /* A validated reset-held update already owns both SRAM banks. Read its
     * one-shot handoff before any stack access or flash-loader copy. */
    li t0, 0x40000520
    lw t1, 0(t0)
    beqz t1, 13f
    fence.i
    li t0, 0x40000500
    li t2, 0x5345414c
    sw t2, 0(t0)
    jr t1
13:
    li sp, 0x20008000
    call boot_main
    j boot_trap                /* an unexpected return also fails closed */
    /* Section begins at 0x80; Ibex mtvec requires a 256-byte-aligned base. */
    .org 0x80
    .globl boot_trap
boot_trap:
    li t0, 0x40000500
    li t1, 0x4641494c
    sw t1, 0(t0)
1:  wfi
    j 1b

    .globl boot_copy_and_enter
boot_copy_and_enter:
    /* struct layout: slot, entry, i_offset, i_length, i_size, d_offset,
     * d_length, d_size, total_length, payload_crc (all 32-bit words).
     */
    lw s0, 0(a0)
    li t0, 0x10000040
    add s0, s0, t0             /* start of XIP payload */
    lw s1, 12(a0)              /* instruction length */
    lw s2, 20(a0)
    addi s2, s2, -64           /* data offset within payload */
    lw s3, 24(a0)
    lw s4, 16(a0)              /* IMEM size */
    lw s5, 28(a0)              /* DMEM size */
    lw s6, 4(a0)               /* validated entry */
    lw s7, 36(a0)              /* expected payload CRC */
    lw s8, 32(a0)
    addi s8, s8, -64           /* total payload length */
    mv s9, a1                  /* fallback slot index */
    li s10, -1                 /* CRC32 initial value */
    li s11, 0                  /* payload index */
    li a2, 0xedb88320
    li a3, 0x20000000
    li a4, 0x20004000
2:  bgeu s11, s8, 7f
    add t0, s0, s11
    lbu t1, 0(t0)
    xor s10, s10, t1
    li t2, 8
3:  andi t3, s10, 1
    neg t3, t3
    and t3, t3, a2
    srli s10, s10, 1
    xor s10, s10, t3
    addi t2, t2, -1
    bnez t2, 3b
    bltu s11, s1, 4f
    bltu s11, s2, 5f
    sub t0, s11, s2
    bgeu t0, s3, 5f
    add t0, a4, t0
    sb t1, 0(t0)
    j 6f
4:  add t0, a3, s11
    sb t1, 0(t0)
    j 6f
5:  bnez t1, 10f              /* padding must remain zero in second pass */
6:  addi s11, s11, 1
    j 2b
7:  not s10, s10
    bne s10, s7, 10f
    mv t0, s1
8:  bgeu t0, s4, 9f
    add t1, a3, t0
    sb zero, 0(t1)
    addi t0, t0, 1
    j 8b
9:  mv t0, s3
11: bgeu t0, s5, 12f
    add t1, a4, t0
    sb zero, 0(t1)
    addi t0, t0, 1
    j 11b
12: fence.i
    li t0, 0x40000500
    li t1, 0x5345414c          /* seal ROM-only IMEM write authority */
    sw t1, 0(t0)
    jr s6
10: mv a0, s9
    li sp, 0x20008000
    j boot_from_index

/* Linker smoke fixture only; not a boot ROM or application acceptance test. */
.section .text.start,"ax"
.globl _start
_start:
  c.nop
  j _start

.section .data,"aw"
.balign 4
fixture_data:
  .word 0x12345678

.section .bss,"aw",@nobits
.balign 4
fixture_bss:
  .space 16

/* Protected lite program storage is the first 2 KiB of retained SRAM. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { program (rx) : ORIGIN = 0x30000000, LENGTH = 2048 }
SECTIONS {
  .text : { KEEP(*(.text.start)) *(.text*) *(.rodata*) } > program
  /DISCARD/ : { *(.comment*) *(.note*) *(.eh_frame*) }
}

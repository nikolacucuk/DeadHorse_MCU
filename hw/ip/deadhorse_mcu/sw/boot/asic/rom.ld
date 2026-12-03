/* Immutable 64 KiB boot address space; Ibex reset fetch is base + 0x80. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { ROM (rx) : ORIGIN = 0, LENGTH = 64K }
SECTIONS {
  .text ORIGIN(ROM) + 0x80 : { KEEP(*(.text.start)) *(.text .text.*) *(.rodata .rodata.*) } > ROM
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame*) }
}
ASSERT(SIZEOF(.text) <= 0xff80, "boot ROM overflow")
ASSERT(boot_trap == 0x100, "Ibex trap vector must be at 0x100")

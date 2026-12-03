/* Split-bank application layout; the ROM copies the separately packed sections. */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
  IMEM (rx) : ORIGIN = 0x20000000, LENGTH = 16K
  DMEM (rw) : ORIGIN = 0x20004000, LENGTH = 16K
}

SECTIONS {
  .text : ALIGN(4) {
    __imem_start = .;
    KEEP(*(.text.start .text.start.*))
    *(.text .text.*)
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(4);
    __imem_end = .;
  } > IMEM

  .data : ALIGN(4) {
    __data_start = .;
    *(.data .data.* .sdata .sdata.*)
    . = ALIGN(4);
    __data_end = .;
  } > DMEM

  .bss (NOLOAD) : ALIGN(4) {
    __bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    __bss_end = .;
  } > DMEM

  __stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
  PROVIDE(__global_pointer$ = ORIGIN(DMEM) + 0x800);
  ASSERT(__imem_end <= ORIGIN(IMEM) + LENGTH(IMEM), "IMEM overflow")
  ASSERT(__bss_end <= __stack_top, "DMEM overflow")
}

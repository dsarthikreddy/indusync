ENTRY(rvtest_entry_point)
SECTIONS {
  . = 0x80000000;
  .text : { *(.text.init) *(.text .text.*) }
  . = ALIGN(16);
  .rodata : { *(.rodata .rodata.*) }
  .data : { *(.data .data.* .sdata .sdata.*) }
  .tohost : { *(.tohost) }
  .bss : { *(.bss .bss.*) *(COMMON) }
}

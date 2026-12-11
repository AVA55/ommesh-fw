/* ============================================================================
 * Shared Linker Sections: Espressif ESP32-S3 (Xtensa LX7)
 * Included by all ESP32-S3 board linker.ld files after defining MEMORY.
 * Always places *(.literal*) BEFORE *(.text*) so Xtensa l32r offsets are valid.
 * ============================================================================ */

ENTRY(_start)

_stack_top = 0x3FCE0000;

SECTIONS
{
    .iram0.text :
    {
        _iram_start = .;
        KEEP(*(.iram0.vectors))
        . = ALIGN(16);
        *(.iram0.literal .iram0.literal.*)
        KEEP(*(.iram0.text .iram0.text.*))
        . = ALIGN(16);
        _iram_end = .;
    } > iram_seg

    /* Reserve physical SRAM occupied by .iram0.text so DRAM never overlaps IRAM */
    .dram0.dummy (NOLOAD) :
    {
        . = . + SIZEOF(.iram0.text);
        . = ALIGN(16);
    } > dram_seg

    .dram0.data :
    {
        _data_start = .;
        *(.data .data.*)
        . = ALIGN(4);
        _data_end = .;
    } > dram_seg

    .dram0.bss (NOLOAD) :
    {
        . = ALIGN(4);
        _bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        _bss_end = .;
    } > dram_seg

    /* Survives a soft reset: fault marker written by the exception handler (F-STAB-003). */
    .noinit (NOLOAD) : ALIGN(4)
    {
        KEEP(*(.noinit .noinit.*))
        . = ALIGN(4);
    } > dram_seg

    .flash.rodata :
    {
        _rodata_start = .;
        KEEP(*(.rodata_desc))
        *(.rodata .rodata.*)
        . = ALIGN(4);
        KEEP(*(.mcrs .mcrs.*))
        . = ALIGN(16);
        _rodata_end = .;
    } > drom_seg

    /* Advance IROM past .flash.rodata to next 64KB MMU page (+0x20 header offset) */
    .flash.irom_dummy (NOLOAD) :
    {
        . = . + SIZEOF(.flash.rodata);
        . = ALIGN(0x10000) + 0x20;
    } > irom_seg

    .flash.text :
    {
        _text_start = .;
        *(.literal .literal.*)
        *(.text .text.*)
        . = ALIGN(16);
        _text_end = .;
    } > irom_seg

    /DISCARD/ :
    {
        *(.comment)
        *(.note*)
        *(.eh_frame*)
        *(.xtensa.info)
        *(.xt.prop*)
        *(.xt.lit*)
    }
}

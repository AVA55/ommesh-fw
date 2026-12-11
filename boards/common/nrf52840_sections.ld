/* ============================================================================
 * Shared Linker Sections: Nordic nRF52840 (Cortex-M4F, Thumb-2)
 * Included by all nRF52840 board linker.ld and standalone installer.ld files
 * after defining their board-specific MEMORY { FLASH ...; RAM ...; } block.
 * ============================================================================ */
ENTRY(Reset_Handler)

PHDRS
{
    flash PT_LOAD FLAGS(5); /* PF_R | PF_X */
    ram   PT_LOAD FLAGS(6); /* PF_R | PF_W */
}

_estack = ORIGIN(RAM) + LENGTH(RAM);

SECTIONS
{
    .isr_vector : ALIGN(4)
    {
        KEEP(*(.isr_vector))
    } > FLASH :flash

    .text : ALIGN(4)
    {
        *(.text .text.*)
        . = ALIGN(4);
    } > FLASH :flash

    .rodata : ALIGN(4)
    {
        *(.rodata .rodata.*)
        . = ALIGN(4);
        KEEP(*(.mcrs .mcrs.*))
        . = ALIGN(4);
    } > FLASH :flash

    .data : ALIGN(4)
    {
        _sdata = .;
        *(.data .data.*)
        . = ALIGN(4);
        _edata = .;
    } > RAM AT > FLASH :ram

    _sidata = LOADADDR(.data);

    .bss (NOLOAD) : ALIGN(4)
    {
        _sbss = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        _ebss = .;
    } > RAM :ram

    /* Survives a soft reset: fault marker written by Fault_Handler (F-STAB-003). */
    .noinit (NOLOAD) : ALIGN(4)
    {
        KEEP(*(.noinit .noinit.*))
        . = ALIGN(4);
    } > RAM :ram

    /DISCARD/ :
    {
        *(.ARM.exidx* .ARM.extab* .ARM.attributes .comment)
    }
}

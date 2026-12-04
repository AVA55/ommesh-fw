/* ============================================================================
 * Linker Script: Heltec Mesh Node T096 (Adafruit UF2 + SoftDevice S140 6.1.1)
 * Exact bounds from C:\projects\meshcore_rust\firmware\models\t096\memory.x
 * ============================================================================ */
ENTRY(Reset_Handler)

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00026000, LENGTH = 0x84000 - 0x26000 - 64
    RAM   (rwx) : ORIGIN = 0x20004000, LENGTH = 256K - 16K
}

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

    /DISCARD/ :
    {
        *(.ARM.exidx* .ARM.extab* .ARM.attributes .comment)
    }
}

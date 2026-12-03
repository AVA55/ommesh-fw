/* ============================================================================
 * Linker Script: Standalone Pure-ASM LilyGO T-Echo (nRF52840) OTA Installer
 * Lives at 0x000ED000..0x000F0000 (12 KiB) between application and bootloader.
 * Exact bounds from C:\projects\meshcore_rust\firmware\models\t-echo\installer\memory.x
 * ============================================================================ */
ENTRY(Reset_Handler)

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x000ED000, LENGTH = 12K
    RAM   (rwx) : ORIGIN = 0x20000008, LENGTH = 256K - 8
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

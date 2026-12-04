/* ============================================================================
 * MeshCore Pure Assembly — Seeed XIAO ESP32-C6 Linker Script
 * Exact ESP32-C6 Memory Map (matches esp-hal / ESP-IDF 2nd-stage bootloader):
 *   Flash XIP (IROM/DROM): 0x42000020 .. 0x42400000 (4 MB flash, +0x20 header)
 *   HP SRAM   (IRAM/DRAM): 0x40800000 .. 0x4086E610 (441 KB below bootloader)
 * Compatible with: esptool --chip esp32c6 elf2image
 * ============================================================================ */

ENTRY(_start)

MEMORY
{
    /* Flash XIP memory (unified I-Bus / D-Bus mapping on ESP32-C6).
     * 0x20 offset accounts for ESP image header (0x18) + segment header (0x08)
     * so physical flash address % 64KB == virtual address % 64KB. */
    IROM (rx)  : ORIGIN = 0x42000020, LENGTH = 0x400000 - 0x20

    /* High-Power SRAM (512 KB total; 32 KB cache + bootloader segment at 0x4086E610) */
    RAM  (rwx) : ORIGIN = 0x40800000, LENGTH = 0x6E610
}

SECTIONS
{
    /* 1. Flash XIP code & read-only data merged into a single IROM segment
     *    starting at 0x42000020 so all flash-mapped sections share one 64KB
     *    MMU page cleanly for esptool --chip esp32c6 elf2image. */
    .text : ALIGN(4)
    {
        _text_start = .;
        KEEP(*(.init))
        KEEP(*(.init.*))
        *(.text .text.*)
        . = ALIGN(4);
        _text_end = .;
        _rodata_start = .;
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        . = ALIGN(4);
        KEEP(*(.mcrs .mcrs.*))
        . = ALIGN(4);
        _rodata_end = .;
    } > IROM

    /* 2. HP SRAM trap vector, initialized data, zero-initialized .bss, stack */
    .trap : ALIGN(256)
    {
        _trap_start = .;
        KEEP(*(.trap))
        KEEP(*(.trap.*))
        . = ALIGN(4);
        _trap_end = .;
    } > RAM

    .iram : ALIGN(4)
    {
        _iram_start = .;
        KEEP(*(.iram .iram.*))
        . = ALIGN(4);
        _iram_end = .;
    } > RAM

    .data : ALIGN(4)
    {
        _data_start = .;
        PROVIDE(__global_pointer$ = . + 0x800);
        *(.sdata .sdata.*)
        *(.data .data.*)
        . = ALIGN(4);
        _data_end = .;
    } > RAM

    .bss (NOLOAD) : ALIGN(4)
    {
        _bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(16);
        _bss_end = .;
    } > RAM

    _stack_top = (ORIGIN(RAM) + LENGTH(RAM)) & ~15;

    /DISCARD/ :
    {
        *(.comment)
        *(.eh_frame*)
        *(.riscv.attributes)
    }
}

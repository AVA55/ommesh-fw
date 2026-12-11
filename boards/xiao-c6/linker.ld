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
     * ESP-IDF 2nd-stage bootloader asserts rom_index == 2 (separate DROM + IROM
     * flash-mapped segments, each 64KB+0x20 aligned). */
    DROM (r)   : ORIGIN = 0x42000020, LENGTH = 0x020000 - 0x20
    IROM (rx)  : ORIGIN = 0x42020020, LENGTH = 0x3E0000 - 0x20

    /* High-Power SRAM (512 KB total; 32 KB cache + bootloader segment at 0x4086E610) */
    RAM  (rwx) : ORIGIN = 0x40800000, LENGTH = 0x6E610
}

SECTIONS
{
    /* 1. Flash DROM (segment 0): esp_app_desc_t at 0x42000020 + read-only data */
    .rodata : ALIGN(4)
    {
        _rodata_start = .;
        KEEP(*(.rodata_desc))
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        . = ALIGN(4);
        KEEP(*(.mcrs .mcrs.*))
        . = ALIGN(4);
        _rodata_end = .;
    } > DROM

    /* 2. HP SRAM trap vector, IRAM, initialized data, zero-initialized .bss */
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

    /* 3. Flash IROM (segment 2): executable code at 0x42020020 */
    .text : ALIGN(4)
    {
        _text_start = .;
        KEEP(*(.init))
        KEEP(*(.init.*))
        *(.text .text.*)
        . = ALIGN(4);
        _text_end = .;
    } > IROM

    .bss (NOLOAD) : ALIGN(4)
    {
        _bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(16);
        _bss_end = .;
    } > RAM

    /* Survives a soft reset: fault marker written by the trap handler (F-STAB-003). */
    .noinit (NOLOAD) : ALIGN(4)
    {
        KEEP(*(.noinit .noinit.*))
        . = ALIGN(4);
    } > RAM

    _stack_top = (ORIGIN(RAM) + LENGTH(RAM)) & ~15;

    /DISCARD/ :
    {
        *(.comment)
        *(.eh_frame*)
        *(.riscv.attributes)
    }
}

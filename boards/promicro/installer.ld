/* Linker Script: Standalone nRF52840 Pro Micro / T114 OTA Installer @ 0xEA000 (12 KiB) */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x000EA000, LENGTH = 12K
    RAM   (rwx) : ORIGIN = 0x20000008, LENGTH = 256K - 8
}
INCLUDE nrf52840_sections.ld

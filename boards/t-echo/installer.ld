/* Linker Script: Standalone LilyGO T-Echo (nRF52840) OTA Installer @ 0xED000 (12 KiB) */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x000ED000, LENGTH = 12K
    RAM   (rwx) : ORIGIN = 0x20000008, LENGTH = 256K - 8
}
INCLUDE nrf52840_sections.ld

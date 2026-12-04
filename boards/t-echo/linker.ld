/* Linker Script: LilyGO T-Echo (nRF52840, Adafruit UF2 bootloader) */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00026000, LENGTH = 0xED000 - 0x26000
    RAM   (rwx) : ORIGIN = 0x20000008, LENGTH = 256K - 8
}
INCLUDE nrf52840_sections.ld

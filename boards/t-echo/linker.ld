/* Linker Script: LilyGO T-Echo (nRF52840, Adafruit UF2 + SoftDevice S140 6.1.1) */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00026000, LENGTH = 0xED000 - 0x26000
    RAM   (rwx) : ORIGIN = 0x20004000, LENGTH = 256K - 16K
}
INCLUDE nrf52840_sections.ld

/* Linker Script: Heltec Mesh Node T096 (Adafruit UF2 + SoftDevice S140 6.1.1) */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00026000, LENGTH = 0x84000 - 0x26000 - 64
    RAM   (rwx) : ORIGIN = 0x20004000, LENGTH = 256K - 16K
}
INCLUDE nrf52840_sections.ld

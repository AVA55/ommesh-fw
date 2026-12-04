/* Minimal Xtensa LX7 (Linux Windowed ABI) CRT0 for freestanding C QEMU tests */
    .text
    .align 4
    .global _start
    .type _start, @function
_start:
    /* Linux user-mode entry: set up minimal window frame and call test_main */
    call8   test_main
    mov     a6, a10         /* exit code */
    movi    a2, 118         /* __NR_exit */
    syscall
1:  j       1b

    .align 4
    .global sys_exit
    .type sys_exit, @function
sys_exit:
    entry   sp, 16
    mov     a6, a2          /* exit code */
    movi    a2, 118         /* __NR_exit */
    syscall
1:  j       1b

    .align 4
    .global sys_write
    .type sys_write, @function
sys_write:
    /* void sys_write(const void *buf, uint32_t len) -> write(1, buf, len) */
    entry   sp, 16
    mov     a4, a3          /* len */
    mov     a3, a2          /* buf */
    movi    a6, 1           /* stdout */
    movi    a2, 13          /* __NR_write */
    syscall
    retw.n

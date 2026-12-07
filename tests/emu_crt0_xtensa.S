/* Interactive Firmware Emulator CRT0 for Xtensa LX7 (Linux Windowed ABI under qemu-xtensa-static) */
    .text
    .align 4
    .global _start
    .type _start, @function
_start:
    call8   emu_main
    mov     a6, a10         /* exit code */
    movi    a2, 118         /* __NR_exit */
    syscall
1:  j       1b

    .align 4
    .global sys_exit
    .type sys_exit, @function
sys_exit:
    entry   sp, 16
    mov     a6, a2
    movi    a2, 118         /* __NR_exit */
    syscall
1:  j       1b

    .align 4
    .global sys_read
    .type sys_read, @function
sys_read:
    /* int sys_read(int fd=a2, void *buf=a3, uint32_t len=a4) */
    entry   sp, 16
    mov     a6, a2          /* arg0 = fd */
    /* a3 = buf, a4 = len already in place */
    movi    a2, 12          /* __NR_read */
    syscall
    retw.n

    .align 4
    .global sys_write_fd
    .type sys_write_fd, @function
sys_write_fd:
    /* int sys_write_fd(int fd=a2, const void *buf=a3, uint32_t len=a4) */
    entry   sp, 16
    mov     a6, a2          /* arg0 = fd */
    /* a3 = buf, a4 = len already in place */
    movi    a2, 13          /* __NR_write */
    syscall
    retw.n

    .align 4
    .global sys_write
    .type sys_write, @function
sys_write:
    /* void sys_write(const void *buf=a2, uint32_t len=a3) -> write(2, buf, len) */
    entry   sp, 16
    mov     a4, a3          /* len */
    mov     a3, a2          /* buf */
    movi    a6, 2           /* stderr */
    movi    a2, 13          /* __NR_write */
    syscall
    retw.n

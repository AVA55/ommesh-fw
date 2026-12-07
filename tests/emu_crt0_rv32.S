/* Interactive Firmware Emulator CRT0 for RISC-V RV32IMAC (Linux ILP32 under qemu-riscv32-static) */
    .section .text._start, "ax", @progbits
    .balign 4
    .globl _start
    .type _start, @function
_start:
    call    emu_main
    /* fall through to sys_exit(a0) */

    .globl sys_exit
    .type sys_exit, @function
sys_exit:
    li      a7, 93          /* __NR_exit */
    ecall
1:  j       1b

    .globl sys_read
    .type sys_read, @function
sys_read:
    /* int sys_read(int fd, void *buf, uint32_t len) */
    li      a7, 63          /* __NR_read */
    ecall
    ret

    .globl sys_write_fd
    .type sys_write_fd, @function
sys_write_fd:
    /* int sys_write_fd(int fd, const void *buf, uint32_t len) */
    li      a7, 64          /* __NR_write */
    ecall
    ret

    .globl sys_write
    .type sys_write, @function
sys_write:
    /* void sys_write(const void *buf, uint32_t len) -> write(2, buf, len) on stderr */
    mv      a2, a1
    mv      a1, a0
    li      a0, 2           /* stderr */
    li      a7, 64          /* __NR_write */
    ecall
    ret

/* Minimal RISC-V RV32IMAC (Linux ILP32) CRT0 for freestanding C QEMU tests */
    .section .text._start, "ax", @progbits
    .balign 4
    .globl _start
    .type _start, @function
_start:
    call    test_main
    /* fall through to sys_exit(a0) */

    .globl sys_exit
    .type sys_exit, @function
sys_exit:
    li      a7, 93          /* __NR_exit */
    ecall
1:  j       1b

    .globl sys_write
    .type sys_write, @function
sys_write:
    /* void sys_write(const void *buf, uint32_t len) -> write(1, buf, len) */
    mv      a2, a1
    mv      a1, a0
    li      a0, 1           /* stdout */
    li      a7, 64          /* __NR_write */
    ecall
    ret

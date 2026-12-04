/* Minimal ARM Thumb-2 (Linux EABI) CRT0 for freestanding C QEMU tests */
    .syntax unified
    .cpu cortex-m4
    .thumb

    .section .text._start, "ax", %progbits
    .global _start
    .type _start, %function
    .thumb_func
_start:
    bl      test_main
    /* fall through to sys_exit(r0) */

    .global sys_exit
    .type sys_exit, %function
    .thumb_func
sys_exit:
    movs    r7, #1          /* __NR_exit */
    svc     #0
1:  b       1b

    .global sys_write
    .type sys_write, %function
    .thumb_func
sys_write:
    /* void sys_write(const void *buf, uint32_t len) -> write(1, buf, len) */
    push    {r7, lr}
    mov     r2, r1
    mov     r1, r0
    movs    r0, #1          /* stdout */
    movs    r7, #4          /* __NR_write */
    svc     #0
    pop     {r7, pc}

/* Interactive Firmware Emulator CRT0 for ARM Thumb-2 (Linux EABI under qemu-arm-static) */
    .syntax unified
    .cpu cortex-m4
    .thumb

    .section .text._start, "ax", %progbits
    .global _start
    .type _start, %function
    .thumb_func
_start:
    bl      emu_main
    /* fall through to sys_exit(r0) */

    .global sys_exit
    .type sys_exit, %function
    .thumb_func
sys_exit:
    movs    r7, #1          /* __NR_exit */
    svc     #0
1:  b       1b

    .global sys_read
    .type sys_read, %function
    .thumb_func
sys_read:
    /* int sys_read(int fd, void *buf, uint32_t len) */
    push    {r7, lr}
    movs    r7, #3          /* __NR_read */
    svc     #0
    pop     {r7, pc}

    .global sys_write_fd
    .type sys_write_fd, %function
    .thumb_func
sys_write_fd:
    /* int sys_write_fd(int fd, const void *buf, uint32_t len) */
    push    {r7, lr}
    movs    r7, #4          /* __NR_write */
    svc     #0
    pop     {r7, pc}

    .global sys_write
    .type sys_write, %function
    .thumb_func
sys_write:
    /* void sys_write(const void *buf, uint32_t len) -> write(2, buf, len) on stderr */
    push    {r7, lr}
    mov     r2, r1
    mov     r1, r0
    movs    r0, #2          /* stderr so stdout stays clean for mux protocol */
    movs    r7, #4          /* __NR_write */
    svc     #0
    pop     {r7, pc}

/* Bare-metal RISC-V driver.  Output goes to the PUTCHAR register of the memory-mapped
 * I/O block; main() returns into crt0, which writes the EXIT register. */
#include <stdint.h>

#ifndef N_NAMES
#define N_NAMES 8
#endif
#ifndef SEED
#define SEED 0x2545F491u
#endif

#define MMIO_PUTCHAR (*(volatile uint32_t *)0x20000000u)

extern void demo_run(int n_names, uint32_t seed);

void demo_putc(char c) { MMIO_PUTCHAR = (uint8_t)c; }

int main(void)
{
    demo_run(N_NAMES, SEED);
    return 0;
}

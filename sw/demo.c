/* The demo program: generate names and print "<name> <hash of all logits>" lines.
 * Shared by the host build and the RISC-V build; output must be byte-identical. */
#include "gpt.h"

extern void demo_putc(char c);              /* provided by the platform (host or RISC-V) */

static void put_str(const char *s)
{
    while (*s)
        demo_putc(*s++);
}

static void put_hex32(uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4)
        demo_putc("0123456789abcdef"[(v >> i) & 15]);
}

void demo_run(int n_names, uint32_t seed)
{
    uint32_t rng = seed, all = 2166136261u;
    char name[GPT_CTX + 2];
    for (int i = 0; i < n_names; i++) {
        uint32_t h = 2166136261u;
        gpt_generate_name(name, &rng, &h);
        put_str(name);
        demo_putc(' ');
        put_hex32(h);
        demo_putc('\n');
        all = (all ^ h) * 16777619u;
    }
    put_str("DONE ");
    put_hex32(all);
    demo_putc('\n');
}

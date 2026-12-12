/* Host (x86) driver: the reference the RISC-V run is compared with.
 *   main_host gen  <n_names> <seed>      same output as the RISC-V program
 *   main_host eval                        teacher-forced logits for names read from stdin
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gpt.h"

extern void demo_run(int n_names, uint32_t seed);

void demo_putc(char c) { putchar(c); }

static int eval_names(void)
{
    char line[64];
    int32_t logits[GPT_VOCAB];
    while (fgets(line, sizeof line, stdin)) {
        line[strcspn(line, "\r\n")] = '\0';
        int len = (int)strlen(line);
        if (len < 1 || len > GPT_CTX - 1)
            continue;
        int tok = 0;
        for (int pos = 0; pos <= len; pos++) {
            gpt_step(tok, pos, logits);
            printf("%s %d", line, pos);
            for (int i = 0; i < GPT_VOCAB; i++)
                printf(" %d", (int)logits[i]);
            printf("\n");
            if (pos < len)
                tok = line[pos] - 'a' + 1;
        }
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 4 && !strcmp(argv[1], "gen")) {
        demo_run(atoi(argv[2]), (uint32_t)strtoul(argv[3], NULL, 0));
        return 0;
    }
    if (argc == 2 && !strcmp(argv[1], "eval"))
        return eval_names();
    fprintf(stderr, "usage: %s gen <n> <seed> | eval < names.txt\n", argv[0]);
    return 2;
}

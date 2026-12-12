/* Integer-only inference for the tiny GPT (see model/gpt_np.py for the float model).
 *
 * Freestanding: needs only <stdint.h>.  The same source is built for the host
 * (x86, used as the reference) and for the RISC-V core (rv32im).  There is no
 * floating point anywhere; every operation has a single, defined integer result,
 * so both builds must print identical numbers.
 *
 * Number formats:  activations and logits are int32 with 14 fractional bits (Q14);
 *                  weights are int16 with a per-tensor shift (see weights.h).
 */
#ifndef GPT_H
#define GPT_H

#include <stdint.h>

#define GPT_VOCAB 27       /* 0 = start/end marker, 1..26 = 'a'..'z' */
#define GPT_CTX   16       /* context length */
#define GPT_DIM   32       /* embedding width */
#define GPT_HEADS 4
#define GPT_HDIM  (GPT_DIM / GPT_HEADS)
#define GPT_FF    (4 * GPT_DIM)
#define GPT_ACT_FRAC 14    /* fractional bits of activations */

/* Run one token through the network at position `pos` (0 .. GPT_CTX-1), appending
 * its key/value vectors to the cache.  Positions must be fed in order 0,1,2,...
 * logits[GPT_VOCAB] receives the next-token scores in Q14. */
void gpt_step(int token, int pos, int32_t *logits);

/* Draw a token from softmax(logits) using (and advancing) a xorshift32 state. */
int gpt_sample(const int32_t *logits, uint32_t *rng);

uint32_t gpt_xorshift32(uint32_t *state);

/* FNV-1a over the 4 bytes of each value, little-endian; used to fingerprint logits. */
uint32_t gpt_hash_logits(uint32_t h, const int32_t *logits);

/* Generate one name (lower-case, NUL-terminated, at most GPT_CTX+1 characters).
 * `hash` is folded over the logits of every step.  Returns the length. */
int gpt_generate_name(char *buf, uint32_t *rng, uint32_t *hash);

#endif

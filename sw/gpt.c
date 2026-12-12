#include "gpt.h"
#include "weights.h"

_Static_assert(GPT_DIM == 32, "rmsnorm divides by GPT_DIM with a shift of 5");
_Static_assert(GPT_ACT_FRAC == 14, "constants below assume Q14");
_Static_assert(sizeof(W_WTE) / 2 == GPT_VOCAB * GPT_DIM, "WTE size");
_Static_assert(sizeof(W_WPE) / 2 == GPT_CTX * GPT_DIM, "WPE size");
_Static_assert(sizeof(W_WQ) / 2 == GPT_DIM * GPT_DIM, "WQ size");
_Static_assert(sizeof(W_W1) / 2 == GPT_FF * GPT_DIM, "W1 size");
_Static_assert(sizeof(W_W2) / 2 == GPT_DIM * GPT_FF, "W2 size");
_Static_assert(sizeof(W_WOUT) / 2 == GPT_VOCAB * GPT_DIM, "WOUT size");

#define LOG2E_Q14 23637          /* round(log2(e) * 2^14) */
#define RMS_EPS_Q28 2684         /* round(1e-5 * 2^28): epsilon in the Q28 mean-square */

static int32_t k_cache[GPT_CTX][GPT_DIM];
static int32_t v_cache[GPT_CTX][GPT_DIM];

/* out[j] = (sum_i x[i] * W[j][i]) >> s, rounded to nearest, W stored [out][in].
 * `s` must be a compile-time constant at every call site (the function is inlined),
 * so that the 64-bit shift needs no library routine. */
static inline __attribute__((always_inline))
void matvec(int32_t *out, const int32_t *x, const int16_t *W, int n_in, int n_out, const int s)
{
    for (int j = 0; j < n_out; j++) {
        const int16_t *w = W + j * n_in;
        int64_t acc = (int64_t)1 << (s - 1);
        for (int i = 0; i < n_in; i++)
            acc += (int64_t)x[i] * w[i];
        out[j] = (int32_t)(acc >> s);
    }
}

/* floor(sqrt(n)), digit-by-digit; only constant shifts. */
static uint64_t isqrt64(uint64_t n)
{
    uint64_t res = 0, bit = (uint64_t)1 << 62;
    while (bit > n)
        bit >>= 2;
    while (bit) {
        if (n >= res + bit) {
            n -= res + bit;
            res = (res >> 1) + bit;
        } else {
            res >>= 1;
        }
        bit >>= 2;
    }
    return res;
}

/* out = x / sqrt(mean(x^2) + eps), all Q14.  Safe for out == x. */
static void rmsnorm(int32_t *out, const int32_t *x)
{
    int64_t ss = 0;
    for (int i = 0; i < GPT_DIM; i++)
        ss += (int64_t)x[i] * x[i];                       /* Q28 */
    uint64_t mean = (uint64_t)(ss >> 5) + RMS_EPS_Q28;    /* / GPT_DIM, Q28 */
    uint32_t rms = (uint32_t)isqrt64(mean);               /* Q14 */
    if (rms == 0)
        rms = 1;
    uint32_t inv = (1u << 28) / rms;                      /* 1/rms, Q14 */
    for (int i = 0; i < GPT_DIM; i++)
        out[i] = (int32_t)(((int64_t)x[i] * inv + (1 << 13)) >> 14);
}

/* 2^-y for y >= 0 in Q14, result in Q16, by table lookup with linear interpolation. */
static int32_t exp2neg(uint32_t y)
{
    uint32_t ip = y >> 14;
    if (ip >= 17)
        return 0;
    uint32_t fr = y & 0x3FFF;
    uint32_t i = fr >> 8, r = fr & 0xFF;
    int32_t a = EXP2_LUT[i], b = EXP2_LUT[i + 1];
    int32_t v = a + (((b - a) * (int32_t)r) >> 8);
    return v >> ip;
}

/* e[i] = exp(s[i] - max(s)) in Q16 for n scores (Q14); returns sum of e[]. */
static uint32_t exp_row(int32_t *e, const int32_t *s, int n)
{
    int32_t m = s[0];
    for (int i = 1; i < n; i++)
        if (s[i] > m)
            m = s[i];
    uint32_t sum = 0;
    for (int i = 0; i < n; i++) {
        int64_t d = (int64_t)m - s[i];                    /* >= 0, Q14 */
        int64_t y = (d * LOG2E_Q14) >> 14;                /* d * log2(e) */
        if (y > ((int64_t)31 << 14))
            y = (int64_t)31 << 14;
        e[i] = exp2neg((uint32_t)y);
        sum += (uint32_t)e[i];
    }
    return sum;                                           /* >= 65536 (the max element) */
}

static void attention(int32_t *out, const int32_t *q, int pos)
{
    int32_t sc[GPT_CTX], e[GPT_CTX];
    for (int h = 0; h < GPT_HEADS; h++) {
        const int off = h * GPT_HDIM;
        for (int t = 0; t <= pos; t++) {
            int64_t acc = (int64_t)1 << 13;
            for (int d = 0; d < GPT_HDIM; d++)
                acc += (int64_t)q[off + d] * k_cache[t][off + d];
            sc[t] = (int32_t)(acc >> 14);                 /* already scaled by 1/sqrt(hd) via Wq */
        }
        uint32_t sum = exp_row(e, sc, pos + 1);
        for (int t = 0; t <= pos; t++)
            e[t] = (int32_t)(((uint32_t)e[t] << 14) / sum);   /* probability, Q14 */
        for (int d = 0; d < GPT_HDIM; d++) {
            int64_t acc = (int64_t)1 << 13;
            for (int t = 0; t <= pos; t++)
                acc += (int64_t)e[t] * v_cache[t][off + d];
            out[off + d] = (int32_t)(acc >> 14);
        }
    }
}

void gpt_step(int token, int pos, int32_t *logits)
{
    int32_t x[GPT_DIM], h[GPT_DIM], q[GPT_DIM], a[GPT_DIM], t[GPT_DIM], u[GPT_FF];

    for (int i = 0; i < GPT_DIM; i++)
        x[i] = (int32_t)W_WTE[token * GPT_DIM + i] * (1 << (14 - S_WTE))
             + (int32_t)W_WPE[pos * GPT_DIM + i] * (1 << (14 - S_WPE));
    rmsnorm(x, x);

    rmsnorm(h, x);
    matvec(q, h, W_WQ, GPT_DIM, GPT_DIM, S_WQ);
    matvec(k_cache[pos], h, W_WK, GPT_DIM, GPT_DIM, S_WK);
    matvec(v_cache[pos], h, W_WV, GPT_DIM, GPT_DIM, S_WV);
    attention(a, q, pos);
    matvec(t, a, W_WO, GPT_DIM, GPT_DIM, S_WO);
    for (int i = 0; i < GPT_DIM; i++)
        x[i] += t[i];

    rmsnorm(h, x);
    matvec(u, h, W_W1, GPT_DIM, GPT_FF, S_W1);
    for (int i = 0; i < GPT_FF; i++)
        if (u[i] < 0)
            u[i] = 0;
    matvec(t, u, W_W2, GPT_FF, GPT_DIM, S_W2);
    for (int i = 0; i < GPT_DIM; i++)
        x[i] += t[i];

    rmsnorm(h, x);
    matvec(logits, h, W_WOUT, GPT_DIM, GPT_VOCAB, S_WOUT);
}

uint32_t gpt_xorshift32(uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

int gpt_sample(const int32_t *logits, uint32_t *rng)
{
    int32_t e[GPT_VOCAB];
    uint32_t sum = exp_row(e, logits, GPT_VOCAB);
    uint32_t r = gpt_xorshift32(rng) % sum;
    uint32_t c = 0;
    for (int i = 0; i < GPT_VOCAB; i++) {
        c += (uint32_t)e[i];
        if (r < c)
            return i;
    }
    return GPT_VOCAB - 1;                                 /* not reachable: r < sum */
}

uint32_t gpt_hash_logits(uint32_t h, const int32_t *logits)
{
    for (int i = 0; i < GPT_VOCAB; i++) {
        uint32_t v = (uint32_t)logits[i];
        for (int b = 0; b < 4; b++) {
            h ^= (v >> (8 * b)) & 0xFFu;
            h *= 16777619u;
        }
    }
    return h;
}

int gpt_generate_name(char *buf, uint32_t *rng, uint32_t *hash)
{
    int32_t logits[GPT_VOCAB];
    int n = 0, tok = 0;
    for (int pos = 0; pos < GPT_CTX; pos++) {
        gpt_step(tok, pos, logits);
        *hash = gpt_hash_logits(*hash, logits);
        tok = gpt_sample(logits, rng);
        if (tok == 0)
            break;
        buf[n++] = (char)('a' + tok - 1);
    }
    buf[n] = '\0';
    return n;
}

# The GPT model and its integer implementation

## What the model is

A character-level, decoder-only transformer ("GPT") trained to generate **first names**.

| | |
|---|---|
| Vocabulary | 27 symbols: 0 = start / end of name, 1..26 = `a`..`z` |
| Context length | 16 (a name has at most 15 letters, plus the end marker) |
| Embedding width | 32 |
| Layers / heads | 1 layer, 4 heads of width 8 |
| Feed-forward | 32 -> 128 -> 32, ReLU |
| Normalisation | RMSNorm without learned gain, pre-norm; no biases anywhere |
| Output | separate (untied) linear head, 32 -> 27 |
| Parameters | **14,528** (the 1/sqrt(8) attention scale is folded into Wq at export) |

It is deliberately small: it has to run, in an RTL simulation, at about 27,000 cycles per second, and
every name takes about one million cycles.

**Do not expect much from it.** It produces name-like strings (`luncey`, `rondah`, `kezliya`), not
real understanding. Validation loss is 2.047 nats/char (uniform guessing over 27 symbols is 3.30).

## Provenance and credit

* The idea and the dataset follow Andrej Karpathy's **makemore** (names dataset, MIT license:
  `model/data/names.txt`, 32,032 names) and his minimal-GPT and `llama2.c` projects. **This is not a
  copy of any of them**: the model code (`model/gpt_np.py`, with hand-written backpropagation), the
  training script, the quantisation, the integer inference code, the CPU and the tests were written for
  this project. No pretrained weights are used; the weights come from `model/train.py`.
* `torch` was not available in the build environment, so training is plain NumPy with explicit
  backpropagation. `model/gradcheck.py` checks that gradient against finite differences in float64:
  108 parameters sampled, worst relative error 2.1e-6.

## Training

`python3 model/train.py`: Adam, cosine learning-rate decay with a 100-step warm-up, batch 128, learning
rate 3e-3, 6,000 steps, seed 1337, split 90 % train / 10 % validation of the names (`default_rng(1337)`).
About two minutes on two CPU cores. Final validation loss **2.0470 nats/char**. Output:
`model/weights_float.npz` (committed, so the repository can be tested without retraining) and
`model/train.log`.

## Quantisation to integers

`python3 model/export.py` writes `sw/weights.h`:

* weights: **int16**, one power-of-two scale per tensor (`w_int = round(w * 2^shift)`, largest shift <= 14
  that fits). All nine tensors ended up with shift 14 because the largest weight magnitude is 1.19.
* activations and logits: **int32 with 14 fractional bits (Q14)**.
* accumulation: **int64** (`mul` + `mulh` on the CPU). A 32-term dot product of Q14 x Q14 values
  needs more than 32 bits.
* relative RMS quantisation error per tensor: 6e-5 .. 2e-4 (`model/weights_meta.json`).
* linear weights are stored transposed (`[out][in]`) so each dot product reads memory sequentially.

## Integer operations (`sw/gpt.c`)

There is **no floating point and no libgcc call** in the program: the compiled binary contains only
`mul`/`mulh`/`mulhu`/`divu`/`remu` (and shifts) from the M extension.

| Operation | How |
|---|---|
| matrix-vector product | int64 accumulator, round to nearest, constant right shift (the function is force-inlined so the shift is a compile-time constant) |
| RMSNorm | sum of squares in int64, `/32`, `+ eps`, digit-by-digit integer square root (`isqrt64`), `inv = 2^28 / rms`, multiply and shift |
| softmax | subtract the max, convert `e^-d` to `2^(-d*log2 e)`, 65-entry table of `2^-(i/64)` with linear interpolation, shift by the integer part; normalise with an integer divide |
| sampling | xorshift32 state, `r = rand % sum`, walk the cumulative sum |
| fingerprint | FNV-1a over the bytes of every logit of every step, printed per name |

Signed right shifts of negative numbers rely on arithmetic shifts, which GCC provides for both the
host and the RISC-V target; the host reference is built with `-fwrapv`.

## How well does the integer model match the float one?

`model/compare.py` feeds 600 validation names (4,250 next-character predictions) through both models,
teacher-forced:

| | |
|---|---|
| maximum absolute logit error | 0.0044 |
| mean absolute logit error | 0.00042 |
| top-1 prediction agrees | 99.98 % |
| cross-entropy, float | 2.0587 nats/char |
| cross-entropy, integer | 2.0587 nats/char |

This is measured on 600 names, not the whole validation set, and on teacher-forced logits; it is
evidence that quantisation does not visibly hurt, not a proof for every input.

## What the program prints, and how it is checked

```
ixtys e68d8cbb        <- the generated name and the FNV-1a hash of all its logits
jayan 6a9208b4
...
DONE fba6fe7e         <- hash over everything
```

The same C source (`sw/gpt.c`, `sw/demo.c`) is compiled twice: for the host (`gcc`, the reference) and
for the CPU (`riscv64-unknown-elf-gcc -march=rv32im`). Because every operation has one defined integer
result, **both must print identical text, bit for bit.** The hash is there so a difference in any
logit, not only in a sampled letter, is noticed. `tb/tb_gpt.sv` compares each character the CPU outputs
with the host's output as it arrives, so a mismatch is reported at the first differing character.

The host build is also run under UBSan + ASan (`-fsanitize=undefined,address`): no findings, and the
output is identical to the optimised build.

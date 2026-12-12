"""Train the tiny GPT on names.txt (NumPy, Adam).  Deterministic for a given seed.

    python3 train.py [--steps N] [--out weights_float.npz]
"""
import argparse
import time
import numpy as np
import gpt_np as g


def load_names(path):
    names = [ln.strip() for ln in open(path) if ln.strip()]
    assert all(1 <= len(n) <= g.T - 1 and n.isalpha() and n.islower() for n in names)
    return names


def to_arrays(names):
    X = np.zeros((len(names), g.T), dtype=np.int64)
    Y = -np.ones((len(names), g.T), dtype=np.int64)
    for i, n in enumerate(names):
        seq = [0] + g.encode(n) + [0]
        X[i, :len(seq) - 1] = seq[:-1]
        Y[i, :len(seq) - 1] = seq[1:]
    return X, Y


def evaluate(P, X, Y, bs=2048):
    tot, cnt = 0.0, 0
    for i in range(0, len(X), bs):
        xb, yb = X[i:i + bs], Y[i:i + bs]
        loss, _ = g.loss_and_grad(P, xb, yb)
        n = (yb >= 0).sum()
        tot += loss * n
        cnt += n
    return tot / cnt


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--steps", type=int, default=6000)
    ap.add_argument("--batch", type=int, default=128)
    ap.add_argument("--lr", type=float, default=3e-3)
    ap.add_argument("--seed", type=int, default=1337)
    ap.add_argument("--data", default="data/names.txt")
    ap.add_argument("--out", default="weights_float.npz")
    a = ap.parse_args()

    names = load_names(a.data)
    rng = np.random.default_rng(a.seed)
    perm = rng.permutation(len(names))
    n_val = len(names) // 10
    val = [names[i] for i in perm[:n_val]]
    trn = [names[i] for i in perm[n_val:]]
    Xt, Yt = to_arrays(trn)
    Xv, Yv = to_arrays(val)
    print(f"{len(trn)} train names, {len(val)} validation names")

    P = g.init_params(seed=a.seed)
    print(f"{g.n_params(P)} parameters")
    m = {k: np.zeros_like(v) for k, v in P.items()}
    s = {k: np.zeros_like(v) for k, v in P.items()}
    b1, b2, eps = 0.9, 0.99, 1e-8
    t0 = time.time()
    for step in range(1, a.steps + 1):
        lr = a.lr * (0.5 * (1 + np.cos(np.pi * (step - 1) / a.steps)))      # cosine decay
        lr = max(lr, a.lr * 0.02) if step < 100 else lr
        if step <= 100:
            lr = a.lr * step / 100                                          # warm-up
        ix = rng.integers(0, len(Xt), size=a.batch)
        loss, G = g.loss_and_grad(P, Xt[ix], Yt[ix])
        for k in P:
            m[k] = b1 * m[k] + (1 - b1) * G[k]
            s[k] = b2 * s[k] + (1 - b2) * G[k] ** 2
            mh = m[k] / (1 - b1 ** step)
            sh = s[k] / (1 - b2 ** step)
            P[k] -= (lr * mh / (np.sqrt(sh) + eps)).astype(P[k].dtype)
        if step % 500 == 0 or step == 1:
            print(f"step {step:5d}  train batch loss {loss:.4f}  val loss {evaluate(P, Xv, Yv):.4f}  "
                  f"({time.time() - t0:.0f}s)", flush=True)

    final = evaluate(P, Xv, Yv)
    print(f"final validation loss {final:.4f} nats/char")
    np.savez(a.out, **P)
    print("saved", a.out)
    samp = np.random.default_rng(7)
    print("samples:", " ".join(g.decode(g.generate(P, samp)) for _ in range(12)))


if __name__ == "__main__":
    main()

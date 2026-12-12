"""Check the hand-written backward pass against finite differences (float64)."""
import sys
import numpy as np
import gpt_np as g


def main():
    rng = np.random.default_rng(1)
    P = g.init_params(seed=3, dtype=np.float64)
    # make weights bigger than at init so that every path carries real signal
    for k in P:
        P[k] = P[k] * 3.0
    B, Tn = 3, 7
    idx = rng.integers(0, g.V, size=(B, Tn))
    tgt = rng.integers(0, g.V, size=(B, Tn))
    tgt[0, -2:] = -1                      # exercise the ignore mask
    loss, G = g.loss_and_grad(P, idx, tgt)

    worst = 0.0
    checked = 0
    big = 0
    h = 1e-6
    for name in g.PARAM_ORDER:
        flat = P[name].reshape(-1)
        gflat = G[name].reshape(-1)
        picks = rng.choice(flat.size, size=min(12, flat.size), replace=False)
        for i in picks:
            old = flat[i]
            flat[i] = old + h
            lp, _ = g.loss_and_grad(P, idx, tgt)
            flat[i] = old - h
            lm, _ = g.loss_and_grad(P, idx, tgt)
            flat[i] = old
            num = (lp - lm) / (2 * h)
            ana = gflat[i]
            rel = abs(num - ana) / max(1e-8, abs(num) + abs(ana))
            if max(abs(num), abs(ana)) > 1e-4:     # ignore ~zero gradients, where a relative error is meaningless
                worst = max(worst, rel)
                big += 1
            checked += 1
            if rel > 1e-5 and abs(num - ana) > 1e-9:
                print(f"MISMATCH {name}[{i}] numeric={num:.9g} analytic={ana:.9g}")
                sys.exit(1)
    assert big >= 40, "too few significant gradients were checked"
    print(f"gradcheck OK: {checked} parameters checked ({big} with |grad|>1e-4), worst relative error {worst:.2e}")


if __name__ == "__main__":
    main()

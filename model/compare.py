"""Compare the integer inference (sw/ host build) with the float model on validation names.

Reports how much accuracy the int16/Q14 arithmetic loses.  Needs the host binary:
    gcc -O2 -std=c11 -o build/gpt_host sw/main_host.c sw/demo.c sw/gpt.c
"""
import subprocess
import sys
import numpy as np
import gpt_np as g
from train import load_names


def validation_names(path="data/names.txt", seed=1337):
    names = load_names(path)
    rng = np.random.default_rng(seed)
    perm = rng.permutation(len(names))
    return [names[i] for i in perm[:len(names) // 10]]          # identical split to train.py


def main():
    host = sys.argv[1] if len(sys.argv) > 1 else "../build/gpt_host"
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 600
    P = {k: v.astype(np.float64) for k, v in np.load("weights_float.npz").items()}
    names = validation_names()[:n]
    out = subprocess.run([host, "eval"], input="\n".join(names) + "\n", capture_output=True, text=True, check=True).stdout
    rows = [ln.split() for ln in out.splitlines()]
    assert len(rows) == sum(len(x) + 1 for x in names), "unexpected number of output rows"

    k = 0
    max_abs = 0.0
    sum_abs = 0.0
    cnt = 0
    agree = 0
    nll_f = 0.0
    nll_q = 0.0
    for name in names:
        toks = [0] + g.encode(name)
        tgts = g.encode(name) + [0]
        lf, _ = g.forward(P, np.array([toks], dtype=np.int64))
        lf = lf[0]
        for pos in range(len(toks)):
            row = rows[k]
            k += 1
            assert row[0] == name and int(row[1]) == pos
            lq = np.array([int(v) for v in row[2:]], dtype=np.float64) / (1 << 14)
            d = np.abs(lq - lf[pos])
            max_abs = max(max_abs, d.max())
            sum_abs += d.sum()
            cnt += d.size
            agree += int(lq.argmax() == lf[pos].argmax())
            for lg, acc in ((lf[pos], "f"), (lq, "q")):
                z = lg - lg.max()
                lp = z[tgts[pos]] - np.log(np.exp(z).sum())
                if acc == "f":
                    nll_f -= lp
                else:
                    nll_q -= lp
    npos = k
    print(f"{len(names)} validation names, {npos} next-character predictions")
    print(f"logit error (int vs float): max {max_abs:.4f}, mean {sum_abs / cnt:.5f}")
    print(f"top-1 prediction agrees in {100.0 * agree / npos:.2f}% of positions")
    print(f"cross-entropy: float {nll_f / npos:.4f}  integer {nll_q / npos:.4f} nats/char "
          f"(difference {nll_q / npos - nll_f / npos:+.4f})")


if __name__ == "__main__":
    main()

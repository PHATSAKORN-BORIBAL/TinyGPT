"""A tiny GPT in plain NumPy, with hand-written backpropagation.

Architecture (decoder-only transformer, 1 layer, no biases, no learned norm gains):

    x  = rmsnorm(wte[tok] + wpe[pos])
    x  = x + Attn(rmsnorm(x))          4 heads, causal
    x  = x + W2 @ relu(W1 @ rmsnorm(x))
    logits = rmsnorm(x) @ Wout

Everything here is float; the integer version lives in sw/gpt.c.  The sizes are
fixed on purpose: the C code and the exported header must agree with them.
"""
import numpy as np

V = 27          # vocabulary: 0 = '.' (start/end of name), 1..26 = 'a'..'z'
T = 16          # context length (block size)
D = 32          # embedding width
H = 4           # attention heads
HD = D // H     # head width
F = 4 * D       # MLP hidden width
EPS = 1e-5      # RMSNorm epsilon (float model only; see sw/gpt.c for the integer one)

PARAM_SHAPES = {
    "wte": (V, D), "wpe": (T, D),
    "wq": (D, D), "wk": (D, D), "wv": (D, D), "wo": (D, D),
    "w1": (D, F), "w2": (F, D),
    "wout": (D, V),
}
PARAM_ORDER = list(PARAM_SHAPES)


def init_params(seed=0, dtype=np.float32):
    rng = np.random.default_rng(seed)
    P = {}
    for name, shape in PARAM_SHAPES.items():
        std = 0.02 if name in ("wte", "wpe") else 1.0 / np.sqrt(shape[0])
        if name in ("wo", "w2"):
            std *= 0.5          # smaller residual branches at start
        if name == "wout":
            std = 0.02
        P[name] = (rng.standard_normal(shape) * std).astype(dtype)
    return P


def n_params(P):
    return sum(v.size for v in P.values())


# ---------------------------------------------------------------- RMSNorm
def rms_fwd(x):
    ms = (x * x).mean(-1, keepdims=True)
    r = 1.0 / np.sqrt(ms + EPS)
    return x * r, (x, r)


def rms_bwd(dy, cache):
    x, r = cache
    dot = (dy * x).sum(-1, keepdims=True)
    return dy * r - x * (r ** 3) * dot / x.shape[-1]


# ---------------------------------------------------------------- forward
def forward(P, idx):
    """idx: (B, Tn) int array.  Returns logits (B, Tn, V) and a cache for backward."""
    B, Tn = idx.shape
    c = {"idx": idx}
    x0 = P["wte"][idx] + P["wpe"][:Tn]
    x, c["n0"] = rms_fwd(x0)
    h, c["n1"] = rms_fwd(x)
    q, k, v = h @ P["wq"], h @ P["wk"], h @ P["wv"]

    def split(a):
        return a.reshape(B, Tn, H, HD).transpose(0, 2, 1, 3)

    qh, kh, vh = split(q), split(k), split(v)
    s = (qh @ kh.transpose(0, 1, 3, 2)) / np.sqrt(HD)
    mask = np.triu(np.ones((Tn, Tn), dtype=bool), 1)
    s = np.where(mask, -1e9, s)
    s = s - s.max(-1, keepdims=True)
    e = np.exp(s)
    p = e / e.sum(-1, keepdims=True)
    a = p @ vh
    am = a.transpose(0, 2, 1, 3).reshape(B, Tn, D)
    x1 = x + am @ P["wo"]
    h2, c["n2"] = rms_fwd(x1)
    u = h2 @ P["w1"]
    r = np.maximum(u, 0)
    x2 = x1 + r @ P["w2"]
    hf, c["n3"] = rms_fwd(x2)
    logits = hf @ P["wout"]
    c.update(h=h, qh=qh, kh=kh, vh=vh, p=p, am=am, h2=h2, u=u, r=r, hf=hf)
    return logits, c


def loss_and_grad(P, idx, targets):
    """Mean cross-entropy over positions where targets >= 0, and its gradient."""
    logits, c = forward(P, idx)
    B, Tn, _ = logits.shape
    valid = targets >= 0
    n = valid.sum()
    z = logits - logits.max(-1, keepdims=True)
    lse = np.log(np.exp(z).sum(-1, keepdims=True))
    logp = z - lse
    tt = np.where(valid, targets, 0)
    nll = -np.take_along_axis(logp, tt[..., None], -1)[..., 0]
    loss = (nll * valid).sum() / n

    dl = np.exp(logp)
    np.put_along_axis(dl, tt[..., None], np.take_along_axis(dl, tt[..., None], -1) - 1, -1)
    dl = dl * valid[..., None] / n

    G = {}
    G["wout"] = c["hf"].reshape(-1, D).T @ dl.reshape(-1, V)
    dhf = dl @ P["wout"].T
    dx2 = rms_bwd(dhf, c["n3"])
    G["w2"] = c["r"].reshape(-1, F).T @ dx2.reshape(-1, D)
    du = (dx2 @ P["w2"].T) * (c["u"] > 0)
    G["w1"] = c["h2"].reshape(-1, D).T @ du.reshape(-1, F)
    dx1 = dx2 + rms_bwd(du @ P["w1"].T, c["n2"])
    G["wo"] = c["am"].reshape(-1, D).T @ dx1.reshape(-1, D)
    dam = dx1 @ P["wo"].T
    da = dam.reshape(B, Tn, H, HD).transpose(0, 2, 1, 3)
    p, qh, kh, vh = c["p"], c["qh"], c["kh"], c["vh"]
    dp = da @ vh.transpose(0, 1, 3, 2)
    dvh = p.transpose(0, 1, 3, 2) @ da
    ds = p * (dp - (dp * p).sum(-1, keepdims=True)) / np.sqrt(HD)
    dqh = ds @ kh
    dkh = ds.transpose(0, 1, 3, 2) @ qh

    def merge(a):
        return a.transpose(0, 2, 1, 3).reshape(B, Tn, D)

    dq, dk, dv = merge(dqh), merge(dkh), merge(dvh)
    hh = c["h"].reshape(-1, D)
    G["wq"] = hh.T @ dq.reshape(-1, D)
    G["wk"] = hh.T @ dk.reshape(-1, D)
    G["wv"] = hh.T @ dv.reshape(-1, D)
    dh = dq @ P["wq"].T + dk @ P["wk"].T + dv @ P["wv"].T
    dx = dx1 + rms_bwd(dh, c["n1"])
    dx0 = rms_bwd(dx, c["n0"])
    G["wte"] = np.zeros_like(P["wte"])
    np.add.at(G["wte"], c["idx"], dx0)
    G["wpe"] = np.zeros_like(P["wpe"])
    G["wpe"][:Tn] = dx0.sum(0)
    return loss, G


# ---------------------------------------------------------------- sampling
def generate(P, rng, temperature=1.0, max_len=T):
    """Sample one name (list of token ids, without the terminating 0)."""
    seq = [0]
    for _ in range(max_len):
        logits, _ = forward(P, np.array([seq], dtype=np.int64))
        z = logits[0, -1] / temperature
        z = z - z.max()
        pr = np.exp(z)
        pr /= pr.sum()
        t = int(rng.choice(V, p=pr))
        if t == 0:
            break
        seq.append(t)
    return seq[1:]


def decode(tokens):
    return "".join(chr(ord("a") + t - 1) for t in tokens)


def encode(name):
    return [ord(ch) - ord("a") + 1 for ch in name]

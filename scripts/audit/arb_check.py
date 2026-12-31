"""Recomputes the MPFR references of oracle/src/mpfr.c with Arb.

Arb (part of FLINT) shares no formulas with oracle/src/mpfr.c and returns an
interval that is proven to hold the exact value. The precision is raised until
both ends round to one double, which is then the correctly rounded result.
A value that does not get there in about a second is "undecided": most are
exact boundaries (0, 1 or infinite), the rest have very large parameters.

    Rscript scripts/audit/dump_references.R bessel 500 1 > references.tsv
    uv run --no-project --with python-flint python scripts/audit/arb_check.py 60 < references.tsv

The argument is the time limit in seconds. Undecided rows go to undecided.tsv.
"""

import sys, struct, signal, collections
from fractions import Fraction
from multiprocessing import Pool
from flint import arb, ctx

D = lambda h: struct.unpack(">d", bytes.fromhex(h))[0]


class TO(Exception):
    pass


def al(*a):
    raise TO()


def todbl(a):
    m, e = a.man_exp()
    m = int(m)
    e = int(e)
    if m == 0:
        return 0.0
    top = m.bit_length() + e
    if top > 1025:
        return float("inf") if m > 0 else float("-inf")
    if top < -1080:
        return 0.0
    try:
        return float(Fraction(m * 2**e) if e >= 0 else Fraction(m, 2**-e))
    except OverflowError:
        return float("inf") if m > 0 else float("-inf")


half = lambda: arb(1) / 2


def bessel(k, x, nu, sc):
    x = arb(x)
    n = arb(nu)
    if k == "J":
        return x.bessel_j(n)
    if k == "Y":
        return x.bessel_y(n)
    if k == "I":
        return x.bessel_i(n, scaled=sc)
    return x.bessel_k(n, scaled=sc)


def special(f, x, y):
    x = arb(x)
    y = arb(y)
    if f == "gamma":
        return x.gamma()
    if f == "lgamma":
        return x.lgamma() if x > 0 else abs(x.gamma()).log()
    if f == "beta":
        return (x.lgamma() + y.lgamma() - (x + y).lgamma()).exp()
    if f == "lbeta":
        return x.lgamma() + y.lgamma() - (x + y).lgamma()
    return x.log1p() if f == "log1p" else x.expm1()


def dist(what, d, v, lo):
    x = arb(v[0])
    p = [arb(q) for q in v[1:]]
    X = v[0]
    G = lambda a, y: y.gamma_lower(a, 1) if lo else y.gamma_upper(a, 1)
    if d == "chisq":
        d = "gamma"
        p = [p[0] / 2, arb(2)]
    if d == "geom":
        d = "nbinom"
        p = [arb(1), p[0]]
    if d in ("norm", "lnorm"):
        z = ((x.log() if d == "lnorm" else x) - p[0]) / p[1]
        if what == "d":
            r = (-z * z / 2).exp() / (p[1] * (2 * arb.pi()).sqrt())
            return r / x if d == "lnorm" else r
        w = z / arb(2).sqrt()
        return (-w if lo else w).erfc() / 2
    if d == "gamma":
        a, s = p
        y = x / s
        return ((a - 1) * y.log() - y - a.lgamma()).exp() / s if what == "d" else G(a, y)
    if d == "beta":
        a, b = p
        if what == "d":
            return (
                (a - 1) * x.log() + (b - 1) * (-x).log1p() + (a + b).lgamma() - a.lgamma() - b.lgamma()
            ).exp()
        return x.beta_lower(a, b, 1) if lo else (1 - x).beta_lower(b, a, 1)
    if d == "t":
        n = p[0]
        if what == "d":
            return ((n + 1) / 2).lgamma().__sub__((n / 2).lgamma()).__sub__(
                (n + 1) / 2 * (x * x / n).log1p()
            ).exp() / (n * arb.pi()).sqrt()
        far = (n / (n + x * x)).beta_lower(n / 2, half(), 1) / 2
        return far if (X < 0) == lo else half() + (x * x / (n + x * x)).beta_lower(half(), n / 2, 1) / 2
    if d == "f":
        m, n = p
        u = m * x / (m * x + n)
        w = n / (m * x + n)
        if what == "d":
            return (
                m / 2 * u.log()
                + n / 2 * w.log()
                + ((m + n) / 2).lgamma()
                - (m / 2).lgamma()
                - (n / 2).lgamma()
            ).exp() / x
        return u.beta_lower(m / 2, n / 2, 1) if lo else w.beta_lower(n / 2, m / 2, 1)
    if d in ("exp", "weibull"):
        if d == "exp":
            y = x * p[0]
            dd = p[0]
        else:
            l = (x / p[1]).log()
            y = (p[0] * l).exp()
            dd = p[0] / p[1] * ((p[0] - 1) * l).exp()
        return dd * (-y).exp() if what == "d" else (-(-y).expm1() if lo else (-y).exp())
    if d == "logis":
        z = (x - p[0]) / p[1]
        if what == "d":
            return (-z).exp() / (p[1] * (1 + (-z).exp()) ** 2)
        return 1 / (1 + (-z if lo else z).exp())
    if d == "cauchy":
        z = (x - p[0]) / p[1]
        return (
            1 / (arb.pi() * p[1] * (1 + z * z))
            if what == "d"
            else arb.atan2(arb(1), -z if lo else z) / arb.pi()
        )
    if d == "unif":
        return 1 / (p[1] - p[0]) if what == "d" else ((x - p[0]) if lo else (p[1] - x)) / (p[1] - p[0])
    if d == "pois":
        if what == "d":
            return (x * p[0].log() - p[0] - (x + 1).lgamma()).exp()
        return p[0].gamma_upper(x + 1, 1) if lo else p[0].gamma_lower(x + 1, 1)
    if d == "binom":
        n, q = p
        if what == "d":
            return (
                (n + 1).lgamma()
                - (x + 1).lgamma()
                - (n - x + 1).lgamma()
                + x * q.log()
                + (n - x) * (-q).log1p()
            ).exp()
        if X == v[1]:
            return arb(1) if lo else arb(0)
        return (1 - q).beta_lower(n - x, x + 1, 1) if lo else q.beta_lower(x + 1, n - x, 1)
    if d in ("nbinom", "nbinom_mu"):
        s = p[0]
        q, c = (p[1], 1 - p[1]) if d == "nbinom" else (s / (s + p[1]), p[1] / (s + p[1]))
        if what == "d":
            return ((x + s).lgamma() - s.lgamma() - (x + 1).lgamma() + s * q.log() + x * c.log()).exp()
        return q.beta_lower(s, x + 1, 1) if lo else c.beta_lower(x + 1, s, 1)
    if d == "hyper":
        m, n, k = [int(q) for q in v[1:]]
        X = int(X)
        L = lambda a, b: (arb(a + 1)).lgamma() - (arb(b + 1)).lgamma() - (arb(a - b + 1)).lgamma()
        t = (L(m, X) + L(n, k - X) - L(m + n, k)).exp()
        if what == "d":
            return t
        s = arb(0)
        a, b = max(0, k - n), min(m, k)
        if lo:
            i = X
            while True:
                s += t
                if i == a:
                    return s
                t = t * i * (n - k + i) / ((m - i + 1) * (k - i + 1))
                i -= 1
        i = X
        while i < b:
            t = t * (m - i) * (k - i) / ((i + 1) * (n - k + i + 1))
            i += 1
            s += t
        return s


def one(line):
    src, fn, args, lo, lg, ref = line.rstrip("\n").rstrip("\t").split("\t")[:6]
    v = [D(h) for h in args.split(",")]
    ref = D(ref)
    lo = lo == "TRUE"
    lg = lg == "TRUE"
    signal.signal(signal.SIGALRM, al)
    signal.setitimer(signal.ITIMER_REAL, 1.0)
    try:
        pr = 160
        while pr <= 40000:
            ctx.prec = pr
            r = (
                bessel(fn, v[0], v[1], lo)
                if src == "bessel"
                else special(fn, *v)
                if src == "special_functions"
                else dist(src, fn, v, lo)
            )
            if lg:
                r = r.log()
            if r.is_finite():
                a, b = todbl(r.lower()), todbl(r.upper())
                if a == b:
                    signal.setitimer(signal.ITIMER_REAL, 0)
                    if a == ref:
                        return src, fn, "same", line, a, ref
                    o = lambda z: struct.unpack(">q", struct.pack(">d", abs(z)))[0]
                    return (
                        src,
                        fn,
                        "1ulp" if abs(o(a) - o(ref)) == 1 and a * ref >= 0 else "DIFF",
                        line,
                        a,
                        ref,
                    )
            pr *= 2
        return src, fn, "undecided", line, None, ref
    except TO:
        return src, fn, "undecided", line, None, ref
    except Exception as e:
        return src, fn, "error " + repr(e)[:60], line, None, ref
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)


def work(c):
    while True:
        c.send(one(c.recv()))


if __name__ == "__main__":
    import multiprocessing as mp, time, random
    from multiprocessing.connection import wait

    mp.set_start_method("fork")
    signal.signal(signal.SIGALRM, al)
    L = [l for l in sys.stdin if l.strip()]
    budget = float(sys.argv[1])
    random.Random(1).shuffle(L)
    R = {}
    t0 = time.time()
    nxt = 0
    W = {}

    def start():
        a, b = mp.Pipe()
        p = mp.Process(target=work, args=(b,), daemon=True)
        p.start()
        return a, p

    def give(a, p):
        global nxt
        if nxt < len(L):
            a.send(L[nxt])
            W[a] = (p, nxt, time.time())
            nxt += 1
        else:
            W.pop(a, None)
            p.kill()

    for _ in range(5):
        give(*start())
    while W and time.time() - t0 < budget:
        for a in wait(list(W), timeout=0.1):
            p, i, _t = W[a]
            R[i] = a.recv()
            give(a, p)
        for a in list(W):
            p, i, t = W[a]
            if time.time() - t > 1.3:
                p.kill()
                del W[a]
                l = L[i].split("\t")
                R[i] = (l[0], l[1], "undecided", L[i], None, D(l[5]))
                give(*start())
    for p, _i, _t in W.values():
        p.kill()
    R = list(R.values())
    print("done", len(R), "of", len(L), f"in {time.time() - t0:.0f}s")
    c = collections.Counter((r[0], r[2]) for r in R)
    for k in sorted(c):
        print(*k, c[k])
    bad = [r for r in R if r[2] not in ("same", "undecided")]
    print("by function:", dict(collections.Counter((r[0], r[1], r[2]) for r in bad)))
    for r in bad[:30]:
        print(
            r[0],
            r[1],
            r[2],
            [D(h) for h in r[3].split("\t")[2].split(",")],
            r[3].split("\t")[3:5],
            "arb",
            r[4],
            "mpfr",
            r[5],
        )
    print("undecided:", dict(collections.Counter((r[0], r[1]) for r in R if r[2] == "undecided")))
    open("undecided.tsv", "w").writelines(r[3] for r in R if r[2] == "undecided")

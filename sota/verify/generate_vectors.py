"""Verify exact math contracts and generate 102,430-word reducer & 65,536-word Plantard vectors."""
from pathlib import Path
import random

import os

ROOT = Path(__file__).resolve().parents[1]
JOURNAL = Path(os.environ["TRICK2RED_JOURNAL_VECTORS"]) if "TRICK2RED_JOURNAL_VECTORS" in os.environ else None
COMPARE = Path(os.environ["TRICK2RED_COMPARE_VECTORS"]) if "TRICK2RED_COMPARE_VECTORS" in os.environ else None

Q = {0: 8_380_417, 1: 3_329, 2: 12_289}
R = {0: 24, 1: 13, 2: 15}
random.seed(20261229)

# Verify exact constants printed for Verilog
for m_id, name in [(0, 'D'), (1, 'K'), (2, 'F')]:
    q, r = Q[m_id], R[m_id]
    qinv = pow(-q, -1, 1 << r)
    print(f"Mont {name}: q={q} r={r} qinv=(-q^-1 mod 2^r)={qinv} (0x{qinv:x})")


def signed(v, n):
    return v - (1 << n) if (v >> (n - 1)) & 1 else v


def mont_expected(mode, data):
    if mode == 0:
        q, r, x = Q[0], R[0], signed(data & ((1 << 47) - 1), 47)
        return (x * pow(1 << r, -1, q)) % q
    if mode == 1:
        q, r = Q[1], R[1]
        lo = signed(data & ((1 << 25) - 1), 25)
        hi = signed((data >> 25) & ((1 << 25) - 1), 25)
        sc = pow(1 << r, -1, q)
        return ((((hi * sc) % q) & 0xfff) << 12) | (((lo * sc) % q) & 0xfff)
    q, r, x = Q[2], R[2], signed(data & ((1 << 29) - 1), 29)
    return (x * pow(1 << r, -1, q)) % q


def direct_expected(mode, data):
    if mode == 0:
        x = signed(data & ((1 << 47) - 1), 47)
        return x % Q[0]
    lo = signed(data & ((1 << 25) - 1), 25)
    hi = signed((data >> 25) & ((1 << 25) - 1), 25)
    return (((hi % Q[1]) & 0xfff) << 12) | ((lo % Q[1]) & 0xfff)


def in_domain(mode, data):
    if mode == 0:
        x = signed(data & ((1 << 47) - 1), 47)
        return abs(x) <= Q[0] * (Q[0] - 1)
    if mode == 1:
        lo = signed(data & ((1 << 25) - 1), 25)
        hi = signed((data >> 25) & ((1 << 25) - 1), 25)
        M = Q[1] * (Q[1] - 1)
        return abs(lo) <= M and abs(hi) <= M
    x = signed(data & ((1 << 29) - 1), 29)
    return abs(x) <= Q[2] * (Q[2] - 1)


def rand_word(mode):
    q = Q[mode]
    M = q * (q - 1)
    corners = [0, 1, -1, q - 1, -(q - 1), q, -q, M, -M, M - 1, -(M - 1)]
    if mode == 1:
        lo = random.choice(corners) if random.random() < 0.08 else random.randint(-M, M)
        hi = random.choice(corners) if random.random() < 0.08 else random.randint(-M, M)
        return (lo & ((1 << 25) - 1)) | ((hi & ((1 << 25) - 1)) << 25)
    bits = 47 if mode == 0 else 29
    x = random.choice(corners) if random.random() < 0.08 else random.randint(-M, M)
    return x & ((1 << bits) - 1)


# Build 102,430-word Montgomery stream (strictly within |x| <= q(q-1))
mont_rows = []
if JOURNAL and JOURNAL.exists():
    for line in JOURNAL.read_text().splitlines():
        wide, mode, bypass, data, _old = line.split()
        mode, data = int(mode), int(data, 16) & ((1 << 50) - 1)
        if int(wide) and mode in (0, 1, 2) and in_domain(mode, data):
            mont_rows.append((mode, 0, data, mont_expected(mode, data)))
while len(mont_rows) < 102430:
    mode = (0, 1, 2)[len(mont_rows) % 3]
    d = rand_word(mode)
    mont_rows.append((mode, 0, d, mont_expected(mode, d)))
mont_rows = mont_rows[:102430]
(ROOT / "verify" / "mont_vectors.txt").write_text(
    "".join(f"{m} {b} {d:013x} {e:06x}\n" for m, b, d, e in mont_rows),
    encoding="utf8",
)

# Build 102,430-word KaLi-style stream (D & dual-K only, strictly within |x| <= q(q-1))
kali_rows = []
for m, b, d, _ in mont_rows:
    if m in (0, 1):
        kali_rows.append((m, 0, d, direct_expected(m, d)))
while len(kali_rows) < 102430:
    mode = len(kali_rows) & 1
    d = rand_word(mode)
    kali_rows.append((mode, 0, d, direct_expected(mode, d)))
kali_rows = kali_rows[:102430]
(ROOT / "verify" / "kali_vectors.txt").write_text(
    "".join(f"{m} {b} {d:013x} {e:06x}\n" for m, b, d, e in kali_rows),
    encoding="utf8",
)


# Build 65,536-word Plantard stream directly from revision/compare/source/vectors.txt
def bp_val(q, l, b):
    return (b * (-pow(q, -1, 1 << (2 * l)))) % (1 << (2 * l))


plant_rows = []
if COMPARE and COMPARE.exists():
    for line in COMPARE.read_text().splitlines():
        wide, mode, _lazy, data, _old = line.split()
        mode, data = int(mode), int(data, 16)
        if not int(wide) or mode not in (0, 1):
            continue
        if mode == 0:
            a, b = data & 0x7fffff, (data >> 24) & 0x7fffff
            if a >= Q[0] or b >= Q[0]:
                continue
            pa, pbp = a, bp_val(Q[0], 24, b)
            exp = (a * b * pow(1 << 48, -1, Q[0])) % Q[0]
        else:
            a0, a1 = data & 0xfff, (data >> 12) & 0xfff
            b0, b1 = (data >> 24) & 0xfff, (data >> 36) & 0xfff
            if max(a0, a1, b0, b1) >= Q[1]:
                continue
            pa = a0 | (a1 << 12)
            pbp = bp_val(Q[1], 14, b0) | (bp_val(Q[1], 14, b1) << 28)
            sc = pow(1 << 28, -1, Q[1])
            exp = ((a0 * b0 * sc) % Q[1]) | (((a1 * b1 * sc) % Q[1]) << 12)
        plant_rows.append((mode, pa, pbp, exp))
        if len(plant_rows) == 65536:
            break

# Add explicit corner cases + randoms if < 65536
corners_d = [(0, 0), (0, Q[0] - 1), (Q[0] - 1, 0), (Q[0] - 1, Q[0] - 1), (1, 1), (Q[0] - 1, 1)]
for a, b in corners_d:
    if len(plant_rows) < 65536:
        plant_rows.append((0, a, bp_val(Q[0], 24, b), (a * b * pow(1 << 48, -1, Q[0])) % Q[0]))
while len(plant_rows) < 65536:
    mode = len(plant_rows) & 1
    if mode == 0:
        a, b = random.randrange(Q[0]), random.randrange(Q[0])
        plant_rows.append((0, a, bp_val(Q[0], 24, b), (a * b * pow(1 << 48, -1, Q[0])) % Q[0]))
    else:
        a0, a1 = random.randrange(Q[1]), random.randrange(Q[1])
        b0, b1 = random.randrange(Q[1]), random.randrange(Q[1])
        sc = pow(1 << 28, -1, Q[1])
        pa = a0 | (a1 << 12)
        pbp = bp_val(Q[1], 14, b0) | (bp_val(Q[1], 14, b1) << 28)
        exp = ((a0 * b0 * sc) % Q[1]) | (((a1 * b1 * sc) % Q[1]) << 12)
        plant_rows.append((1, pa, pbp, exp))

(ROOT / "verify" / "plantard_vectors.txt").write_text(
    "".join(f"{m} {pa:06x} {pbp:014x} {e:06x}\n" for m, pa, pbp, e in plant_rows),
    encoding="utf8",
)
print(f"Generated mont={len(mont_rows)}, kali={len(kali_rows)}, plantard={len(plant_rows)} vectors.")

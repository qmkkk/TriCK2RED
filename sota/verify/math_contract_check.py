#!/usr/bin/env python3
"""Reproducible arithmetic gate for the supplied SOTA RTL contracts.

This script intentionally records counterexamples instead of proceeding to RTL
when a required exactness condition fails.
"""
from __future__ import annotations

import json
import random
from pathlib import Path


SEED = 20261229
RNG = random.Random(SEED)


def montgomery_check(q: int, r: int, samples: int = 100_000) -> dict:
    radix = 1 << r
    q_inv = (-pow(q, -1, radix)) % radix
    inv_radix = pow(radix, -1, q)
    xs = [0, 1, -1, q * (q - 1), -q * (q - 1)]
    xs += [RNG.randint(-q * (q - 1), q * (q - 1)) for _ in range(samples)]
    first_too_negative = None
    first_identity_failure = None
    max_abs_t = 0
    for x in xs:
        m = ((x % radix) * q_inv) % radix
        if m >= radix // 2:
            m -= radix
        numerator = x + m * q
        assert numerator % radix == 0
        t = numerator // radix
        max_abs_t = max(max_abs_t, abs(t))
        expected = (x * inv_radix) % q
        corrected = t + q if t < 0 else t - q if t >= q else t
        if t < -q and first_too_negative is None:
            first_too_negative = {"x": x, "m": m, "t": t, "once_plus_q": t + q}
        if corrected != expected and first_identity_failure is None:
            first_identity_failure = {
                "x": x,
                "m": m,
                "t": t,
                "single_correction": corrected,
                "expected": expected,
            }
    return {
        "q": q,
        "r": r,
        "q_inv": q_inv,
        "samples_including_edges": len(xs),
        "max_abs_t_observed": max_abs_t,
        "first_t_below_minus_q": first_too_negative,
        "first_single_correction_mismatch": first_identity_failure,
    }


def plantard_check(q: int, l: int, samples: int = 1_000_000) -> dict:
    modulus = 1 << (2 * l)
    q_inv = (-pow(q, -1, modulus)) % modulus
    inv_radix = pow(modulus, -1, q)
    pairs = [(0, 0), (0, q - 1), (q - 1, 0), (q - 1, q - 1), (1, 1), (1, q - 1)]
    pairs += [(RNG.randrange(q), RNG.randrange(q)) for _ in range(samples)]
    first_mismatch = None
    for a, b in pairs:
        b_prime = (b * q_inv) % modulus
        p = (a * b_prime) % modulus
        t = (p >> l) + 2
        raw = (t * q) >> l
        out = raw - q if raw >= q else raw
        expected = (a * b * inv_radix) % q
        if out != expected and first_mismatch is None:
            first_mismatch = {
                "a": a,
                "b": b,
                "p": p,
                "t": t,
                "raw": raw,
                "single_correction": out,
                "expected": expected,
            }
    return {
        "q": q,
        "l": l,
        "q_inv": q_inv,
        "samples_including_edges": len(pairs),
        "first_mismatch": first_mismatch,
    }


def main() -> None:
    report = {
        "seed": SEED,
        "montgomery": [
            montgomery_check(8_380_417, 24),
            montgomery_check(3_329, 13),
            montgomery_check(12_289, 15),
        ],
        "plantard": [
            plantard_check(8_380_417, 24),
            plantard_check(3_329, 14),
        ],
    }
    out = Path(__file__).with_name("math_contract_results.json")
    out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    failed = any(x["first_single_correction_mismatch"] for x in report["montgomery"])
    failed |= any(x["first_mismatch"] for x in report["plantard"])
    print("CONTRACT_GATE=" + ("FAIL" if failed else "PASS"))


if __name__ == "__main__":
    main()

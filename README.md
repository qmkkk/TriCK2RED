# TriCK2RED

Core RTL, matched Artix-7 SOTA baseline implementations, exact digit-range verification scripts, and post-route benchmark summaries accompanying the manuscript:

> **Exact Widths for a Shared Dual-Lane Reducer over Three Lattice Moduli**  
> Ziyue Gong (Corresponding Author) and Tianyu He

## Repository Contents

| Path | Description |
|---|---|
| `rtl/late.v`, `rtl/shell.v` | Proposed seven-cycle, zero-DSP shared K-RED reducer with OR-embedded centering bias and programmable guard-column carry control (ML-DSA $q=8{,}380{,}417$, dual-lane ML-KEM $q=3{,}329$, and Falcon $q=12{,}289$). |
| `at_synth.tcl` | Vivado 2026.1 out-of-context synthesis/PnR script including the post-synthesis `DONT_TOUCH` 4-bit CARRY4 sum-port grouping step for clean two-corner SDF simulation. |
| `width_check.py` | Exact digit-range and second-stage packing inequality verification script (covering all 83,951,616 origin pairs across D, K, and F). |
| `sota/rtl/` | Synthesizable Verilog-2001 matched baselines: `mont_dsp.v`, `mont_logic.v`, `kali_shared.v`, `plantard.v`, and registered wrappers (`shell_red.v`, `shell_plantard.v`). |
| `sota/verify/` | Deterministic vector generator (`generate_vectors.py`), arithmetic contract verifier (`math_contract_check.py`), testbenches (`red_tb.sv`, `plantard_tb.sv`), and OOC constraints (`ooc_red.xdc`, `ooc_plantard.xdc`). |
| `sota/impl_sota.tcl`, `sota/parse_sota.py` | Vivado batch PnR script and report parser producing `sota_summary.csv`/`.json`. |
| `results/` | Verified summary datasets: `fpga_44.csv`, `sota_summary.csv`, `cells_45nm.csv`, `delay.csv`, and `width_check.json`. |

## Quick Verification

```bash
# 1. Verify exact math contracts & generate deterministic RTL/netlist test vectors
python sota/verify/math_contract_check.py
python sota/verify/generate_vectors.py

# 2. Simulate any baseline in Icarus Verilog (example: plantard6)
iverilog -g2012 -DDUT=plantard6 -o plantard6.vvp sota/rtl/plantard.v sota/rtl/shell_plantard.v sota/verify/plantard_tb.sv
vvp plantard6.vvp
```

Note: `width_check.py` expects `../revision/research/intervals.json` when run inside the full project tree; verified outputs are included in `results/width_check.json`.

## Headline Artix-7 Results (XC7A100T-CSG324-1, Vivado 2026.1)

| Design | Clock | Cycles | Modes | LUT | FF | CARRY4 | DSP | WNS (ns) | WHS (ns) |
|---|---:|---:|---|---:|---:|---:|---:|---:|---:|
| **Shared Guard (Selectable, Embedded)** | 4 ns | 7 | D, dual-K, F | 220 | 391 | 49 | 0 | +0.229 | +0.026 |
| **Shared U/C Guard (Canonical)** | 4 ns | 7 | D, dual-K, F | **207** | 387 | **48** | 0 | +0.248 | +0.026 |
| Montgomery (DSP, $r=24,13,15$) | 4 ns | 7 | D, dual-K, F | 351 | 370 | 74 | 5 | +0.201 | +0.092 |
| Montgomery (0-DSP Proth) | 4 ns | 7 | D, dual-K, F | 417 | 551 | 95 | 0 | +0.110 | +0.054 |
| KaLi-style Shift-Add (D+2K only) | 4 ns | 7 | D, dual-K | 432 | 472 | 102 | 0 | −1.688 | +0.064 |
| **Centered Multiplier (Ours)** | 4 ns | 10 | D, dual-K | **279** | **426** | **62** | 2 | **+0.170** | +0.043 |
| Improved Plantard ($l=24,14$) | 4 ns | 10 | D, dual-K | 325 | 451 | 98 | 4 | −0.209 | +0.043 |
| Improved Plantard ($l=24,14$) | 6 ns | 10 | D, dual-K | 325 | 451 | 98 | 4 | +1.403 | +0.129 |

## License

Released under the [MIT License](LICENSE).

"""Parse actual Vivado 2026.1 post-route reports & RTL/netlist logs into sota_summary.csv/json."""
from pathlib import Path
import csv
import json
import re

ROOT = Path(__file__).resolve().parent


def get(pat, s):
    m = re.search(pat, s, re.M)
    assert m, f"Pattern not found: {pat}"
    return m.group(1).strip()


SPECS = [
    ("mont_dsp",    4.0,  7, "D, dual-K, F", "mont_dsp_rtl.log"),
    ("mont_logic",  4.0,  7, "D, dual-K, F", "mont_logic_rtl.log"),
    ("kali_shared", 4.0,  7, "D, dual-K",    "kali_shared_rtl.log"),
    ("plantard4",   4.0, 10, "D, dual-K",    "plantard4_rtl.log"),
    ("plantard6",   6.0, 10, "D, dual-K",    "plantard6_rtl.log"),
]

rows = []
for tag, period, cycles, modes, rtl_log_name in SPECS:
    p = ROOT / "run" / tag
    res = (p / "result.txt").read_text(encoding="utf8")
    timing = (p / "timing.rpt").read_text(encoding="utf8")
    util = (p / "utilization.rpt").read_text(encoding="utf8")
    route = (p / "route.rpt").read_text(encoding="utf8")
    rtl_log = (ROOT / "verify" / rtl_log_name).read_text(encoding="utf8")
    net_log = (p / "net_sim.log").read_text(encoding="utf8")

    assert "checking unconstrained_internal_endpoints (0)" in timing, tag
    assert int(get(r"nets with routing errors\.+\s*:\s*(\d+)", route)) == 0, tag
    assert get(r"routable nets\.+\s*:\s*(\d+)", route) == get(r"fully routed nets\.+\s*:\s*(\d+)", route), tag

    stat = get(r"^\s*core_clk\s+([-\d.]+\s+[-\d.]+\s+\d+\s+\d+\s+[-\d.]+)\s+", timing).split()
    ws, tns, fail, wh = float(stat[0]), float(stat[1]), int(stat[2]), float(stat[4])
    assert abs(ws - float(get(r"setup=(\S+)", res))) < 1e-4, tag
    assert abs(wh - float(get(r"hold=(\S+)", res))) < 1e-4, tag

    lut = int(get(r"^\|\s*Slice LUTs\s*\|\s*(\d+)", util))
    ff = int(get(r"^\|\s*Slice Registers\s*\|\s*(\d+)", util))
    c4 = int(get(r"^\|\s*CARRY4\s*\|\s*(\d+)", util))
    dsp = int(get(r"^\|\s*DSPs\s*\|\s*(\d+)", util))

    rtl_m = re.search(r"PASS sent=(\d+) checked=(\d+) mismatches=0", rtl_log)
    net_m = re.search(r"PASS sent=(\d+) checked=(\d+) mismatches=0", net_log)
    assert rtl_m and rtl_m.group(1) == rtl_m.group(2), (tag, rtl_log)
    assert net_m and net_m.group(1) == net_m.group(2), (tag, net_log)

    rows.append(dict(
        design_id=tag,
        target_ns=period,
        cycles=cycles,
        modes=modes,
        LUT=lut,
        FF=ff,
        CARRY4=c4,
        DSP=dsp,
        WNS=ws,
        WHS=wh,
        TNS=tns,
        fail=fail,
        met=(ws >= 0 and wh >= 0),
        rtl_checked=int(rtl_m.group(2)),
        net_checked=int(net_m.group(2)),
        src=get(r"Source:\s+(\S+)", timing),
        dst=get(r"Destination:\s+(\S+)", timing),
        levels=get(r"Logic Levels:\s+(.+)", timing),
    ))

with open(ROOT / "sota_summary.csv", "w", newline="", encoding="utf8") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
    w.writeheader()
    w.writerows(rows)
(ROOT / "sota_summary.json").write_text(json.dumps(rows, indent=2) + "\n", encoding="utf8")
print("Parsed and verified all 5 SOTA builds:")
for r in rows:
    print(f"  {r['design_id']:12s} {r['target_ns']:3.1f}ns {r['cycles']:2d}c | LUT={r['LUT']:4d} FF={r['FF']:4d} C4={r['CARRY4']:3d} DSP={r['DSP']:2d} | WNS={r['WNS']:+.3f} WHS={r['WHS']:+.3f} fail={r['fail']:3d} | RTL={r['rtl_checked']} NET={r['net_checked']}")

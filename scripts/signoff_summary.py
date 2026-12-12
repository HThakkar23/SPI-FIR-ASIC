#!/usr/bin/env python3
"""Pull the signoff numbers out of a LibreLane run's final metrics.json.

usage: python scripts/signoff_summary.py runs/<tag>
"""
import json
import sys
from pathlib import Path

run = Path(sys.argv[1])
m = json.loads((run / "final" / "metrics.json").read_text())

def g(key, default="n/a"):
    return m.get(key, default)

print(f"run: {run}")
print("--- area / utilization")
for k in ["design__die__area", "design__core__area", "design__instance__count",
          "design__instance__count__stdcell", "design__instance__area__stdcell",
          "design__instance__utilization", "design__instance__count__class:sequential_cell",
          "design__instance__count__class:multi_input_combinational_cell"]:
    print(f"  {k:55s} {g(k)}")

print("--- timing (worst setup / hold slack per corner, ns)")
corners = sorted({k.split("corner:")[1] for k in m if "timing__setup__ws__corner:" in k})
for c in corners:
    print(f"  {c:22s} setup WS {g('timing__setup__ws__corner:' + c):>10}   "
          f"TNS {g('timing__setup__tns__corner:' + c):>10}   "
          f"hold WS {g('timing__hold__ws__corner:' + c):>10}")
for k in ["timing__setup__ws", "timing__hold__ws", "timing__setup_vio__count", "timing__hold_vio__count",
          "clock__skew__worst_setup", "design__max_slew_violation__count", "design__max_cap_violation__count",
          "design__max_fanout_violation__count"]:
    print(f"  {k:55s} {g(k)}")

print("--- power (W)")
for k in ["power__total", "power__internal__total", "power__switching__total", "power__leakage__total"]:
    print(f"  {k:55s} {g(k)}")

print("--- physical verification")
for k in ["magic__drc_error__count", "klayout__drc_error__count", "design__lvs_error__count",
          "design__lvs_device_difference__count", "design__lvs_net_difference__count",
          "design__xor_difference__count", "route__drc_errors", "antenna__violating__nets",
          "antenna__violating__pins", "route__wirelength", "design__power_grid_violation__count"]:
    print(f"  {k:55s} {g(k)}")

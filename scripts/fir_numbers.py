#!/usr/bin/env python3
"""Derives the design numbers behind spi-fir-asic and lines them up against
what the flow and the simulations actually measured.

  1. accumulator bit growth for 8 signed 8x8 products
  2. throughput and latency of the time-multiplexed MAC at the 50 MHz target
  3. the SPI timing budget implied by oversampling SCLK in the clk domain,
     next to the measured pass/fail sweep from uvm-verification
  4. area: TinyTapeout tile sizes vs the signoff standard-cell area, and the
     serial vs fully parallel MAC comparison from scripts/arch_compare

Run: python scripts/fir_numbers.py
"""
import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
F_CLK = 50e6
T_CLK_NS = 1e9 / F_CLK
TAPS = 8

print("=== 1. Accumulator width ===")
prod_bits = 8 + 8
growth = math.ceil(math.log2(TAPS))
acc_bits = prod_bits + growth
worst = TAPS * (128 * 128)            # (-128) * (-128) on every tap
print(f"  product width            : {prod_bits} bits (signed 8 x signed 8)")
print(f"  growth for {TAPS} terms       : ceil(log2({TAPS})) = {growth} bits")
print(f"  accumulator              : {acc_bits} bits, range [{-(1 << (acc_bits - 1)):,}, {(1 << (acc_bits - 1)) - 1:,}]")
print(f"  worst-case |sum|         : {TAPS} * 128 * 128 = {worst:,}  -> fits: {worst <= (1 << (acc_bits - 1)) - 1 or worst == (1 << (acc_bits - 1))}")
print()

print("=== 2. Throughput and latency at 50 MHz ===")
cycles_per_sample = TAPS
print(f"  one MAC per clock, {TAPS} taps -> {cycles_per_sample} clocks/sample")
print(f"  sustained rate           : {F_CLK / cycles_per_sample / 1e6:.3f} MSa/s")
print(f"  multiplies per second    : {F_CLK / 1e6:.0f} M (one 8x8 multiplier, 100% busy at max rate)")
# pin-to-pin latency: input register (1) + accept (1) + 8 MAC clocks (last one
# writes `result`) + output stage (1); the monitor sees out_valid a clock later
lat = 11
print(f"  pin-to-pin latency       : {lat} clocks = {lat * T_CLK_NS:.0f} ns (measured in RTL and gate-level sim)")
print()

print("=== 3. SPI timing budget (SCLK oversampled in the clk domain) ===")
# MISO must be valid at the master's sampling edge. Worst case from an SCLK
# falling edge to the shifted MISO bit: up to 1 clk to land in the first
# synchronizer flop, 1 more for the second, 1 to register the edge-detected
# shift -> 3 clks, and the master samples half an SCLK period later.
sync_clks = 3
min_half_clks = sync_clks
print(f"  fall-edge -> MISO update : <= {sync_clks} clks (2-FF sync + edge-detect register)")
print(f"  requirement              : SCLK half period >= {min_half_clks} clks "
      f"-> clk/SCLK >= {2 * min_half_clks}, i.e. SCLK <= {F_CLK / (2 * min_half_clks) / 1e6:.2f} MHz")
sweep = [(20, 0), (30, 0), (40, 0), (50, 0), (60, 5), (70, 5), (80, 5), (100, 5)]
print("  measured (fir_reg_test, 5 seeds each, uvm-verification/scripts/spi_speed_sweep.sh):")
for half, passed in sweep:
    print(f"    half {half:3d} ns  SCLK {1e3 / (2 * half):6.2f} MHz  clk/SCLK {2 * half / T_CLK_NS:4.1f}  {passed}/5 pass")
spec_ratio = 8
print(f"  datasheet limit          : clk/SCLK >= {spec_ratio} ({F_CLK / spec_ratio / 1e6:.2f} MHz at 50 MHz),"
      f" 2 clks of margin over the measured edge")
print()

print("=== 4. Area ===")
tiles = {"1x1": (161.00, 111.52), "1x2": (161.00, 225.76), "2x2": (334.88, 225.76)}
m = json.loads((ROOT / "signoff" / "metrics_final.json").read_text())
cell_area = m["design__instance__area__stdcell"]
core_area = m["design__core__area"]
print(f"  signoff std-cell area    : {cell_area:,.1f} um^2  ({m['design__instance__count__stdcell']} cells,"
      f" {m['design__instance__count__class:sequential_cell']} flops)")
for name, (w, h) in tiles.items():
    die = w * h
    print(f"  TinyTapeout {name} tile    : {w:.2f} x {h:.2f} um = {die:9,.1f} um^2 die"
          f" -> cells would be {100 * cell_area / die:5.1f}% of the die")
print(f"  chosen 1x2, core area    : {core_area:,.1f} um^2, utilization {100 * m['design__instance__utilization']:.1f}%")

stats = {}
for top in ("fir_core", "fir_core_parallel"):
    txt = (ROOT / "scripts" / "arch_compare" / f"{top}.stat.txt").read_text()
    area = float(re.search(r"Chip area for (?:top )?module.*?:\s*([0-9.]+)", txt).group(1))
    cells = int(re.search(r"^\s*(\d+)\s+[0-9.Ee+]+\s+cells$", txt, re.M).group(1))
    stats[top] = (cells, area)
s_cells, s_area = stats["fir_core"]
p_cells, p_area = stats["fir_core_parallel"]
print(f"  serial MAC core (taped)  : {s_cells:5d} cells, {s_area:9,.1f} um^2, 1 sample / {TAPS} clks")
print(f"  parallel MAC core        : {p_cells:5d} cells, {p_area:9,.1f} um^2, 1 sample / clk")
print(f"  parallel costs {p_area / s_area:.2f}x the area for {TAPS}x the throughput;"
      f" on its own it is {100 * p_area / core_area:.0f}% of the 1x2 tile's core area")

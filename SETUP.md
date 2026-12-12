# Setup guide

Everything here is open source. The physical design flow runs inside a
Docker image; simulation and synthesis run from the YosysHQ OSS CAD Suite
in Linux (WSL on Windows works).

## 1. Tools

- **Docker**, for LibreLane:
  `docker pull ghcr.io/librelane/librelane:3.0.17` (about 7.5 GB)
- **OSS CAD Suite** (Yosys, Verilator, Icarus, SymbiYosys), extracted
  anywhere, for example `~/eda/oss-cad-suite`, from
  github.com/YosysHQ/oss-cad-suite-build/releases
- **Python 3**, for the scripts in `scripts/`

The sky130 PDK does not need a separate install: LibreLane downloads the
exact version it is pinned to the first time it runs.

## 2. Run the RTL-to-GDS flow

From PowerShell (or any shell, adjusting the path style):

```
docker run --rm -v C:/Users/hthakkar/Desktop/Hardware/spi-fir-asic:/work `
  -v C:/Users/hthakkar/eda/ciel:/ciel -w /work `
  ghcr.io/librelane/librelane:3.0.17 `
  librelane --pdk-root /ciel --pdk sky130A --run-tag final config.json
```

This takes about 15 minutes on 12 cores. When it finishes:

```
python scripts/signoff_summary.py runs/final
```

prints area, per-corner timing, power, and every DRC/LVS/antenna count.
The GDS is `runs/final/final/gds/tt_um_spi_fir.gds`; open it in KLayout
to look at the layout.

## 3. Lint

```
source ~/eda/oss-cad-suite/environment
verilator --lint-only -Wall -Wno-DECLFILENAME --top-module tt_um_spi_fir rtl/*.v
```

This is clean with `-Wall`.

## 4. Verification

The UVM testbench, formal proofs and gate-level simulation live in the
sibling `uvm-verification` project; see its SETUP.md.

## 5. Recompute the numbers

```
python scripts/fir_numbers.py
bash scripts/arch_compare/synth_compare.sh <path to sky130A>
```

The second command needs the PDK path LibreLane downloaded into, for
example `.../ciel/sky130/versions/<hash>/sky130A`.

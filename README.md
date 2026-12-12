# SPI FIR ASIC

An 8-tap, SPI-programmable signed FIR filter taken from Verilog RTL through synthesis, place-and-route, physical verification, and GDSII on the SkyWater 130 nm process. The design is sized and pinned as a TinyTapeout 1x2 tile.

![Final layout](signoff/layout.png)

## At a glance

| Item | Result |
| --- | --- |
| Process | SkyWater `sky130A` |
| Standard-cell library | `sky130_fd_sc_hd` |
| Clock | 50 MHz, 20 ns period |
| Filter | 8 signed 8-bit taps |
| Throughput | 1 accepted sample every 8 clocks |
| Output latency | 11 clocks, 220 ns |
| Die size | 161.00 x 225.76 um |
| Timing | 0 setup and hold violations across 9 corners |
| Physical verification | 0 DRC errors, 0 LVS errors, 0 antenna violations |

## What the design does

The host configures eight signed 8-bit coefficients and an output shift over SPI. It then streams signed 8-bit samples into the TinyTapeout input pins. For each accepted sample, the filter computes:

```text
y[n] = c0*x[n] + c1*x[n-1] + ... + c7*x[n-7]
```

The internal result is calculated at full 19-bit precision. The output path rounds, shifts, and saturates that value to a signed 8-bit result. The full 19-bit value is also available through the SPI register interface.

Samples arriving while the filter is busy are dropped and flagged as an overrun; they are never silently queued.

## Pin interface

| Pin | Direction | Description |
| --- | --- | --- |
| `ui_in[7:0]` | Input | Signed 8-bit sample |
| `uo_out[7:0]` | Output | Rounded, shifted, saturated filter output |
| `uio[0]` | Input | SPI chip select, active low (`CS_N`) |
| `uio[1]` | Input | SPI MOSI |
| `uio[2]` | Output | SPI MISO; high-impedance when `CS_N` is high |
| `uio[3]` | Input | SPI clock, mode 0 (`SCLK`) |
| `uio[4]` | Input | Sample-valid strobe |
| `uio[5]` | Output | Output-valid strobe |
| `uio[6]` | Output | Sticky saturation flag |
| `uio[7]` | Output | Filter busy flag |

All filter logic uses the main `clk` domain. SPI signals are asynchronous to `clk`, so they are synchronized and oversampled rather than used as a second clock domain.

## SPI register map

Each SPI frame starts with a command byte in the form `{rw, 3'b000, addr[3:0]}`, followed by zero or more data bytes. The address auto-increments and wraps during a burst.

| Address | Name | Access | Description |
| --- | --- | --- | --- |
| `0x0`-`0x7` | `COEF0`-`COEF7` | `rw` | Signed tap coefficients |
| `0x8` | `CTRL` | `rw` | `[3:0]` output shift; `[4]` clear, self-clearing |
| `0x9` | `STATUS` | `ro` / `w1c` | `[0]` busy, `[1]` overrun, `[2]` saturated |
| `0xA`-`0xC` | `RESULT2`-`RESULT0` | `ro` | 19-bit result; reading `RESULT2` snapshots all bytes |
| `0xD` | `SAMPLES` | `ro` | Accepted sample count modulo 256 |
| `0xF` | `ID` | `ro` | Constant `0xF1` |

Reading `RESULT2` captures the complete 19-bit result in a shadow register. Subsequent reads of `RESULT1` and `RESULT0` therefore cannot mix bytes from different samples.

## Architecture

```mermaid
flowchart LR
  host["SPI host"]
  samples["ui_in[7:0]\nsample_valid"]
  outputs["uo_out[7:0]\nout_valid"]

  subgraph chip["tt_um_spi_fir"]
    spi["spi_slave\n2-FF sync + oversampling"]
    regs["fir_regs\nregister file + snapshot"]
    core["fir_core\nserial MAC x8\nround / shift / saturate"]
    spi -->|commands + data| regs
    regs -->|coefficients + shift| core
    core -->|result| regs
  end

  host -->|CS_N, MOSI, SCLK| spi
  spi -->|MISO| host
  samples -->|sample| core
  core --> outputs
  regs -.->|status + 19-bit result| spi

  classDef io fill:#e8f1f5,stroke:#2b5d73,color:#183746
  classDef block fill:#f5f1e8,stroke:#8a6d3b,color:#3d301d
  classDef datapath fill:#e8f3e8,stroke:#39734a,color:#1f4128
  class host,samples,outputs io
  class spi,regs block
  class core datapath
```

The FIR core uses one time-multiplexed multiplier for eight multiply-accumulate cycles. This keeps the design within the TinyTapeout tile area:

| Core | Cells | Area | Throughput |
| --- | ---: | ---: | ---: |
| Serial MAC, taped design | 1,109 | 8,682.1 um2 | 1 sample / 8 clocks |
| Parallel MAC | 3,184 | 28,255.8 um2 | 1 sample / clock |

The serial design still supports 6.25 MSa/s at 50 MHz, which is sufficient for audio- and sensor-rate streams.

## RTL structure

| File | Responsibility |
| --- | --- |
| `rtl/tt_um_spi_fir.v` | TinyTapeout top level, reset synchronizer, and input register |
| `rtl/spi_slave.v` | Mode 0 SPI slave, oversampling, framing, and address handling |
| `rtl/fir_regs.v` | Register file, sticky W1C status, and result snapshot |
| `rtl/fir_core.v` | Delay line, serial MAC, rounding, shifting, and saturation |
| `config.json` | LibreLane flow configuration |

## Signoff results

The final run used LibreLane 3.0.17 with `sky130A` and `sky130_fd_sc_hd` at a 50 MHz target clock.

```text
Die                         161.00 x 225.76 um (TinyTapeout 1x2 tile)
Standard cells              2,619 (269 flip-flops)
Cell area                   24,029 um2
Core utilization            78.5%
Worst setup slack           +0.440 ns (ss, 100 C, 1.60 V)
Worst hold slack            +0.106 ns (ff, -40 C, 1.95 V)
Timing violations           0 across 9 corners
DRC                         0 (Magic and KLayout)
LVS                         0 errors and 0 device/net differences
Antenna violations          0
Magic vs KLayout XOR        0 differences
Estimated typical power    13.0 mW at 50 MHz
```

The design initially missed slow-corner setup timing because the MAC, rounding, barrel shift, and saturation comparison shared one stage. Moving the output processing into its own pipeline stage and enabling post-route repair closed timing at `+0.440 ns` without reducing throughput.

The oversampled SPI interface passes simulation at `clk/SCLK = 6.0` (`8.33 MHz`). The documented operating limit is `clk/SCLK >= 8`, or 6.25 MHz SCLK at a 50 MHz system clock, leaving two clocks of margin.

One known flow warning remains: 287 pins exceed LibreLane's default 0.75 ns maximum-transition target at the slow corner, with a worst transition of 1.08 ns. The SkyWater library is characterized to 1.5 ns, and the closed STA results already account for the slower transitions.

## Verification and notable fixes

RTL and post-route gate-level behavior were verified with the UVM testbench in the sibling `uvm-verification` project. The project also includes the final gate netlist and flow summaries under `signoff/`.

Two issues found during development were fixed:

- MISO remained driven briefly after deselection. MISO and its output enable are now gated directly by the `CS_N` pin, preventing contention on a shared SPI bus.
- The output processing stage missed slow-corner setup timing. Pipelining the rounding, shift, and saturation logic closed timing.

## Repository layout

```text
rtl/             Synthesizable Verilog RTL
scripts/         Numeric checks, signoff summary, and architecture comparison
signoff/         Final GDS, gate netlist, layout image, metrics, and summaries
runs/            Full LibreLane run directories
config.json      LibreLane configuration
SETUP.md         Detailed tool, flow, lint, and verification instructions
```

## Quick start

### Check the filter numbers

Requires Python 3:

```bash
python scripts/fir_numbers.py
```

### Run RTL lint

With the YosysHQ OSS CAD Suite available in the shell:

```bash
verilator --lint-only -Wall -Wno-DECLFILENAME \
  --top-module tt_um_spi_fir rtl/*.v
```

### Run the RTL-to-GDS flow

The physical design flow runs in Docker. The complete setup, including the Windows/WSL path and PDK handling, is documented in [SETUP.md](SETUP.md).

The final flow summary can be regenerated with:

```bash
python scripts/signoff_summary.py runs/final
```

The resulting GDS is written to:

```text
runs/final/final/gds/tt_um_spi_fir.gds
```

## Project status

This design is layout-signoff ready but has not been fabricated. A physical chip would require submitting the design through a TinyTapeout shuttle, including its shuttle-specific precheck and tile fee.

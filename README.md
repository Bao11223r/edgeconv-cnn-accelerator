# EdgeConv – Streaming CNN Accelerator (Conv3x3 / ReLU / MaxPool)

SystemVerilog RTL and a layered, self-checking testbench for a small CNN
front-end accelerator: 3x3 convolution, bias, ReLU, 8-bit re-quantization and
optional 2x2 max-pooling on a pixel stream. Configured over APB3, data in and
out over AXI4-Stream, one pixel per clock.

Final-year project, Engineering Physics, VNU University of Engineering and
Technology. Full write-up (Vietnamese): [`docs/thesis_report_vi.pdf`](docs/thesis_report_vi.pdf).

![Top-level block diagram](docs/diagrams/block_diagram.png)

## Highlights

- 9-module RTL, single clock domain, 1 pixel/cycle, 6-stage pipeline with no stall logic.
- Credit-based flow control: S_AXIS TREADY is gated so the 16-entry output FIFO
  can always absorb every pixel in flight. Back-pressure on M_AXIS never loses
  data and the pipeline never needs to stop.
- Line buffer holds only 2 image lines (256 B at W = 128) instead of a full frame.
- Class-based SystemVerilog testbench: drivers, monitors, untimed reference model,
  in-order scoreboard, covergroups, 14 tests, 8 SVA assertions + 5 cover
  properties bound into the DUT.
- 47-item verification plan mapped to tests, coverage and assertions.
- Runs on full Questa/VCS/Xcelium, on Vivado xsim, and on Questa Intel FPGA
  Starter Edition (no verification license) through a `NO_SVV` build option.

## Specification

| Item | Value |
|---|---|
| Input / output | 8-bit unsigned pixels, raster order, AXI4-Stream (TDATA, TVALID, TREADY, TLAST) |
| Image size | W = 3..`MAX_W` (default 128), H = 3..255; W, H >= 4 when pooling |
| Kernel / bias / shift | 9 x signed 8-bit, signed 16-bit, 0..31 |
| Arithmetic | 9 parallel u8 x s8 multipliers, 24-bit accumulator (cannot overflow) |
| Output | `q = acc < 0 ? 0 : min(acc >> SHIFT, 255)`, then optional 2x2/stride-2 max |
| Output size | (W-2) x (H-2), or floor((W-2)/2) x floor((H-2)/2) with pooling |
| Latency | 6 cycles from input handshake to output FIFO |
| Control | APB3, zero wait state, PSLVERR on bad address or config write while busy |
| Interrupt | level, `IRQ_EN & FRAME_DONE`, cleared by write-1 |

### Register map

| Offset | Name | Access | Fields |
|---|---|---|---|
| 0x00 | CTRL | RW | [0] START (self-clearing), [1] POOL_EN, [2] IRQ_EN |
| 0x04 | STATUS | RO | [0] BUSY, [1] DONE, [2] ERR_CFG, [3] ERR_TLAST |
| 0x08 | IMG_SIZE | RW | [7:0] WIDTH, [23:16] HEIGHT |
| 0x0C / 0x10 / 0x14 | KERNEL0..2 | RW | K0..K3, K4..K7, K8 (one byte each) |
| 0x18 | BIAS | RW | [15:0] signed, read back sign-extended |
| 0x1C | QUANT | RW | [4:0] SHIFT |
| 0x20 | IRQ_STAT | W1C | [0] FRAME_DONE |
| 0x24 / 0x28 | PIX_IN_CNT / PIX_OUT_CNT | RO | pixels accepted / sent in the current frame |
| 0x2C | VERSION | RO | 0x434E_0100 |

Configuration registers are locked while BUSY. A START with an illegal size
sets ERR_CFG and the frame does not run. A TLAST on the wrong beat sets
ERR_TLAST but processing continues.

## Micro-architecture

| Stage | Module | Function |
|---|---|---|
| 0 | `line_buffer_win` | 2 line RAMs + three 3-tap shift registers, raster counters, window valid when row, col >= 2 |
| 1 | `conv3x3_mac` | 9 multipliers, s17 products |
| 2 | `conv3x3_mac` | row sums, s19 |
| 3 | `conv3x3_mac` | final sum + bias, s24 |
| 4 | `relu_quant` | ReLU, right shift, saturate to 255 |
| 5 | `maxpool2x2` | half-line buffer, pair/quad max, bypass mux |
| - | `sync_fifo` | 16 x {TLAST, TDATA}, first-word fall-through |
| - | `cnn_ctrl` | IDLE/RUN FSM, credit check, TLAST generation and checking, counters |
| - | `apb_regfile` | APB3 decode, locked config, sticky status, interrupt |

![Datapath](docs/diagrams/datapath_logic.png)

Flow-control argument: a pixel accepted at cycle t reaches the FIFO at t + 6,
and each input produces at most one output. Accepting only when
`count < DEPTH - PIPE_LAT` (10 for a 16-deep FIFO) bounds
`count + in_flight + 1 <= 16`, so the FIFO cannot overflow. `a_fifo_no_overflow`
checks this in every test.

## Verification

![Testbench architecture](docs/diagrams/tb_arch.png)

| Component | File | Role |
|---|---|---|
| Interfaces | `tb/if/apb_if.sv`, `tb/if/axis_if.sv` | clocking blocks for driver, sink and monitor |
| Stimulus | `tb/pkg/cnn_frame_cfg.svh` | random frame: size, 8 kernel presets, bias, shift, image pattern |
| Drivers | `apb_master.svh`, `axis_agents.svh` | APB master, AXIS source with TVALID gaps, AXIS sink with random TREADY |
| Monitors | `apb_monitor.svh`, `axis_agents.svh` | passive, feed model / scoreboard / coverage |
| Reference model | `cnn_ref_model.svh` | integer golden model built from the observed input pixels |
| Scoreboard | `cnn_scoreboard.svh` | in-order compare of TDATA and TLAST |
| Coverage | `cnn_coverage.svh` | frame config, pixel class (ReLU / saturated / normal), register access |
| Environment | `cnn_env.svh` | build/connect, `run_frame()`, status, counter and IRQ checks per frame |
| Tests | `tb/tests/*.svh` | 14 tests, selected with `+TEST=<name>` |
| Assertions | `tb/sva/cnn_acc_sva.sv` | AXIS stability, FIFO overflow, TREADY only when busy, APB phase rules |

The reference model is written from the spec with plain integers and does not
import the RTL package, so width mistakes in the RTL are not hidden.
`model/cnn_golden.py` implements the same algorithm in Python for vector
generation.

### Tests

| Test | Purpose |
|---|---|
| `test_reg_reset`, `test_reg_rw` | reset values, RW/RO behaviour, sign extension, PSLVERR on bad addresses |
| `test_smoke` | 8x8 ramp with identity kernel |
| `test_kernels` | 8 kernel presets with and without pooling |
| `test_pool` | all odd/even output size combinations, 4x4 minimum, random pooled frames |
| `test_corner_size` | 3x3, 128x3, 3x64, 128x128, 128x255 |
| `test_saturation` | ReLU clamp, saturation, accumulator extremes, shift 31 |
| `test_backpressure` | TREADY 10..100 % x TVALID gaps x pooling |
| `test_back2back` | consecutive frames, end of frame detected by polling |
| `test_random` | constrained-random frames with random stress knobs |
| `test_err_cfg`, `test_err_tlast` | illegal sizes, early TLAST |
| `test_busy_lock`, `test_irq` | config lock while busy, IRQ masking, level interrupt, W1C |

The verification plan with all 47 items is in
[`docs/vplan.md`](docs/vplan.md) / [`docs/vplan.csv`](docs/vplan.csv).

### Results

Questa Intel FPGA Starter Edition, `+define+NO_SVV+NO_COVERAGE`, seeds 1 to 10:

| Metric | Result |
|---|---|
| Test runs | 140 / 140 passed (14 tests x 10 seeds) |
| Frames simulated | 3,520 (930 from `test_random`) |
| Output pixels checked against the model | 1,065,473, 0 mismatches |
| SVA failures | 0 |
| RTL bugs found | 1, fixed |
| Functional / code coverage | not measured; needs a simulator with a verification license |

Bug found during regression: the first RTL version ended the frame as soon as
the last output pixel was sent. With pooling and an odd number of conv rows,
the last input row produces no output, so the controller went back to IDLE and
dropped TREADY while 10 input pixels were still waiting; the source stalled.
The frame now ends only when all W x H inputs have been accepted and all
expected outputs have been sent.

## Running

```bash
cd sim

# Questa (full license)
make SIM=questa TEST=test_smoke
make SIM=questa TEST=test_random SEED=7 PLUSARGS="+NUM_FRAMES=200"
make regress SIM=questa
make cov_report SIM=questa

# Questa Intel FPGA Starter Edition
make SIM=questa_fse compile
make SIM=questa_fse TEST=test_pool
./run_regress.sh 1 30            # seed, frames for the random tests

# Synopsys VCS / Cadence Xcelium
make SIM=vcs TEST=test_backpressure
make SIM=xcelium TEST=test_pool
```

Vivado xsim on Windows (Vivado Tcl Shell, inside `sim\`):

```
run_xsim.bat test_smoke 1
run_xsim.bat test_smoke 1 NO_COVERAGE
```

Plusargs: `+TEST=`, `+NUM_FRAMES=`, `+ITERS=`, `+TIMEOUT_US=`, `+DUMP` (writes `waves.vcd`).
Every log ends with a summary and `*** TEST PASSED ***` or `*** TEST FAILED ***`.

Golden model:

```bash
python3 model/cnn_golden.py --demo --w 8 --h 8 --kernel 0,-1,0,-1,4,-1,0,-1,0
python3 model/rtl_cycle_model.py     # cycle model of the RTL vs. golden model
```

## Repository layout

```
rtl/      cnn_acc_pkg, cnn_acc_top, apb_regfile, cnn_ctrl, line_buffer_win,
          conv3x3_mac, relu_quant, maxpool2x2, sync_fifo
tb/       if/ (interfaces), pkg/ (verification classes), tests/, sva/, tb_top.sv
sim/      Makefile, filelists, testlist.txt, run_regress.sh, run_xsim.bat
model/    cnn_golden.py, rtl_cycle_model.py
docs/     vplan.md, vplan.csv, diagrams/, thesis_report_vi.pdf
```

## Next steps

- Measure functional and code coverage on a licensed simulator and close holes.
- Synthesize on an Artix-7 for area and Fmax, then run an edge-detection demo on hardware.
- Multi-channel / multi-filter processing element array, "same" padding, stride 2.
- Port the environment to UVM with an APB register model.

## Author

Hoàng Văn Bảo – Engineering Physics, VNU University of Engineering and Technology, Hanoi.

# EdgeConv – Streaming CNN Accelerator (Conv3x3 / ReLU / MaxPool)

[![ci](https://github.com/Bao11223r/edgeconv-cnn-accelerator/actions/workflows/ci.yml/badge.svg)](https://github.com/Bao11223r/edgeconv-cnn-accelerator/actions/workflows/ci.yml)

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
- Soft `ABORT`: stops a frame at any point, flushes the pipeline and the FIFO,
  and the next frame is bit-exact.
- Class-based SystemVerilog testbench: drivers, monitors, untimed reference model,
  in-order scoreboard, covergroups, 17 tests, 14 SVA assertions + 9 cover
  properties bound into the DUT.
- UVM environment (`tb_uvm/`) with a RAL register model (`uvm_reg_hw_reset_seq`,
  `uvm_reg_bit_bash_seq`), APB and AXI-Stream agents, sharing the golden model
  and covergroups with the class testbench.
- 61-item verification plan mapped to tests, coverage and assertions.
- **100 % code coverage** of the DUT (statement, branch, condition, expression,
  toggle; waivers listed in `sim/cov_waivers.do`) and **100 % functional coverage**
  over 170 regression runs, 0 mismatches in 1.54 M checked pixels.
- Open-source synthesis: Artix-7 utilization with Yosys, ECP5 place & route at
  **105 MHz** with nextpnr. CI on every push (Verilator lint, Python models, synthesis).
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
| Abort | `CTRL.ABORT`: any time during a frame, back to IDLE in 1 cycle, streams flushed |
| Interrupt | level, `IRQ_EN & FRAME_DONE`, cleared by write-1 |

### Register map

| Offset | Name | Access | Fields |
|---|---|---|---|
| 0x00 | CTRL | RW | [0] START (self-clearing), [1] POOL_EN, [2] IRQ_EN, [3] ABORT (self-clearing) |
| 0x04 | STATUS | RO | [0] BUSY, [1] DONE, [2] ERR_CFG, [3] ERR_TLAST, [4] ABORTED |
| 0x08 | IMG_SIZE | RW | [7:0] WIDTH, [23:16] HEIGHT |
| 0x0C / 0x10 / 0x14 | KERNEL0..2 | RW | K0..K3, K4..K7, K8 (one byte each) |
| 0x18 | BIAS | RW | [15:0] signed, read back sign-extended |
| 0x1C | QUANT | RW | [4:0] SHIFT |
| 0x20 | IRQ_STAT | W1C | [0] FRAME_DONE |
| 0x24 / 0x28 | PIX_IN_CNT / PIX_OUT_CNT | RO | pixels accepted / sent in the current frame |
| 0x2C | VERSION | RO | 0x434E_0110 |

Configuration registers are locked while BUSY. A START with an illegal size
sets ERR_CFG and the frame does not run. A TLAST on the wrong beat (early or
missing) sets ERR_TLAST but processing continues: the frame length comes from
IMG_SIZE.

A CTRL write with ABORT = 1 is always accepted. While BUSY only ABORT takes
effect (POOL_EN / IRQ_EN keep their value, a START in the same write is
ignored): the controller returns to IDLE, every pipeline valid bit and the
output FIFO are cleared, STATUS.ABORTED is set, no DONE and no interrupt.
Queued output beats are dropped, so the downstream consumer should be reset
together with the accelerator. ABORT while IDLE does nothing.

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
| - | `cnn_ctrl` | IDLE/RUN FSM, ABORT, credit check, TLAST generation and checking, counters |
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
| Interfaces | `tb/if/apb_if.sv`, `tb/if/axis_if.sv`, `tb/if/rst_if.sv` | clocking blocks for driver, sink and monitor; reset control for mid-test resets |
| Stimulus | `tb/pkg/cnn_frame_cfg.svh` | random frame: size, 8 kernel presets, bias, shift, image pattern |
| Drivers | `apb_master.svh`, `axis_agents.svh` | APB master, AXIS source with TVALID gaps, AXIS sink with random TREADY |
| Monitors | `apb_monitor.svh`, `axis_agents.svh` | passive, feed model / scoreboard / coverage |
| Reference model | `cnn_ref_model.svh` | integer golden model built from the observed input pixels |
| Scoreboard | `cnn_scoreboard.svh` | in-order compare of TDATA and TLAST |
| Coverage | `cnn_coverage.svh` | frame config, TLAST errors, pixel class (ReLU / saturated / normal), register access, where a frame was aborted / reset |
| Environment | `cnn_env.svh` | build/connect, `run_frame()`, status, counter and IRQ checks per frame |
| Tests | `tb/tests/*.svh` | 17 tests, selected with `+TEST=<name>` |
| Assertions | `tb/sva/cnn_acc_sva.sv` | AXIS stability, FIFO overflow, TREADY / pushes / output only when busy, ABORT flush, no needless input stall, APB phase rules |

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
| `test_err_cfg`, `test_err_tlast` | illegal sizes, early and missing TLAST (with pooling and back-pressure) |
| `test_busy_lock`, `test_irq` | config lock while busy, IRQ masking, level interrupt, W1C |
| `test_abort` | ABORT before, during and after the input of a frame, with results still queued in the FIFO; ABORT while idle; ABORT + START; then a checked recovery frame |
| `test_reset_mid_frame` | asynchronous reset in the middle of a frame, register reset values, checked recovery frame |
| `test_throughput` | no back-pressure: 1 pixel / clock on S_AXIS, fixed 7-cycle last-in to last-out latency |

Interrupted frames are not compared beat by beat (the monitors are muted);
the state after the interruption is checked through registers and pins, and
the next frame must be bit-exact, so a pixel left in the pipeline or the FIFO
shows up as a mismatch.

### UVM environment (`tb_uvm/`)

| Component | Role |
|---|---|
| `cnn_uvm_apb.svh` | APB item, driver, monitor, agent, `uvm_reg_adapter` |
| `cnn_uvm_regs.svh` | RAL model of the 12 registers (volatile status fields, W1C, write-only pulses) |
| `cnn_uvm_axis.svh` | AXIS source driver + sequencer (frame sequence), TREADY sink, monitors |
| `cnn_uvm_env.svh` | scoreboard around the shared `cnn_ref_model`, explicit `uvm_reg_predictor`, coverage |
| `cnn_uvm_seq.svh` | virtual sequences: programming through RAL, random frames, abort + recovery |
| `cnn_uvm_tests.svh` | `cnn_uvm_reg_test`, `cnn_uvm_smoke_test`, `cnn_uvm_random_test`, `cnn_uvm_abort_test` |

The verification plan with all 61 items is in
[`docs/vplan.md`](docs/vplan.md) / [`docs/vplan.csv`](docs/vplan.csv).

### Results

Questa Sim 10.6d (verification license), class testbench seeds 1 to 10,
UVM seeds 1 to 5:

| Metric | Result |
|---|---|
| Class testbench runs | 170 / 170 passed (17 tests x 10 seeds) |
| UVM runs | 20 / 20 passed (4 tests x 5 seeds) |
| Frames checked | 2,370 (class TB) + 145 (UVM), plus the aborted / reset frames |
| Output pixels checked against the model | 1,541,633 + 56,859, 0 mismatches |
| SVA failures | 0 |
| Code coverage, DUT | 100 % statements (222), branches (135), FEC conditions (12), FEC expressions (54), toggles (2,488) |
| Functional coverage | 100 % of 4 covergroups, 9 / 9 cover properties |
| Throughput | 1.000 pixel / clock on S_AXIS for every frame size, last output 7 cycles after the last input |

Coverage waivers: 25 toggle bits that cannot change with the default
parameters (counter MSBs above 128 x 255, column bit 7 with MAX_W = 128, ReLU
output bits above 2^19, the constant PREADY), each with its reason in
[`sim/cov_waivers.do`](sim/cov_waivers.do). Two guard conditions that a legal
APB master and the credit check can never reach are excluded with
`coverage off` pragmas in `apb_regfile.sv` and `sync_fifo.sv`.

Older result (Questa Intel FPGA Starter Edition, no coverage): 140 / 140 runs,
1,065,473 pixels, 0 mismatches.

#### Bugs and issues found

| # | Found by | Issue | Fix |
|---|---|---|---|
| 1 | regression (`test_pool`) | the frame ended when the last output was sent; with pooling and an odd number of conv rows the last input row produces no output, so TREADY dropped while input pixels were still waiting | end the frame only when all W x H inputs are accepted and all outputs are sent |
| 2 | `test_abort` | while adding ABORT the FSM still left RUN only on DONE: ABORTED was set but BUSY stayed high and every later config write got PSLVERR | RUN -> IDLE on `abort_set`, and DONE is masked in the abort cycle |
| 3 | ECP5 place & route | critical path START -> 8x8 multipliers -> frame-size registers, 94 MHz | sizes are computed in registers while IDLE (IMG_SIZE cannot change between its write and START), 105 MHz |
| 4 | code coverage | the read-mux `default` was dead code (masked by `addr_valid`) and the `busy` term of the output counter was redundant | read mux decodes bad addresses through `default`; `busy` term removed, `a_out_only_busy` added |
| 5 | UVM seed 3 | testbench race: after an abort the AXIS driver asked for a new item before `stop_sequences()`, UVM_FATAL | the driver waits until the sequencer is cleaned up |

## Synthesis

Open-source flow in [`syn/run_syn.sh`](syn/run_syn.sh) (Yosys with the slang
front end, nextpnr-ecp5), default parameters (MAX_W = 128, FIFO 16):

| Target | LUT | FF | DSP / MULT | Distributed RAM | Fmax |
|---|---|---|---|---|---|
| Artix-7 (`synth_xilinx`, utilization only) | 594 LUT | 645 | 12 DSP48E1 | 16 RAM128X1S + 8 RAM64X1S + 2 RAM32M | - |
| Lattice ECP5-25F, CABGA381 (nextpnr, speed 6) | 1,544 LUT4 | 645 | 12 MULT18X18D | 43 RAMW | 105.3 MHz (target 100) |

Nine multipliers are the convolution, three compute the frame sizes. IO pins
are unconstrained in the ECP5 run, and Fmax moves by a few MHz between
nextpnr versions and placement seeds. Artix-7 timing needs Vivado.

## Running

```bash
cd sim

# Questa (full license). QBIN=<questa>/bin/ picks a specific install.
make lint                                    # Verilator -Wall
make SIM=questa TEST=test_smoke
make SIM=questa TEST=test_random SEED=7 PLUSARGS="+NUM_FRAMES=200"
make regress SIM=questa SEEDS="1 2 3 4 5 6 7 8 9 10"
make cov_report SIM=questa COV_UCDB='logs/ucdb/test_*.ucdb'
./summarize_logs.sh                          # totals over all logs

# UVM environment
make uvm_regress SIM=questa SEEDS="1 2 3 4 5"
make uvm_run SIM=questa UVM_TEST=cnn_uvm_abort_test SEED=3

# Synthesis
../syn/run_syn.sh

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
tb_uvm/   UVM environment, RAL model, uvm_tb_top.sv
sim/      Makefile, filelists, testlist.txt, cov_waivers.do, run_regress.sh, run_xsim.bat
syn/      run_syn.sh (Yosys / nextpnr)
.github/  CI workflow
model/    cnn_golden.py, rtl_cycle_model.py
docs/     vplan.md, vplan.csv, diagrams/, thesis_report_vi.pdf
```

## Next steps

- Vivado implementation on an Artix-7 board and an edge-detection demo on hardware.
- Formal proof of the credit bound (FIFO never overflows) with SymbiYosys.
- Multi-channel / multi-filter processing element array, "same" padding, stride 2.
- Move the class-testbench scenarios that UVM does not cover yet (mid-frame reset, throughput) into UVM sequences.

## Author

Hoàng Văn Bảo – Engineering Physics, VNU University of Engineering and Technology, Hanoi.

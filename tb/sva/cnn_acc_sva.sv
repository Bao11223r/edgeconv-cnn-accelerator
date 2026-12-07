//-----------------------------------------------------------------------------
// File        : cnn_acc_sva.sv
// Description : White-box assertions, bound into cnn_acc_top (VPlan ASSERT-xx).
//               Port names match the signals inside cnn_acc_top so that
//               `bind cnn_acc_top cnn_acc_sva u_sva (.*);` works.
//-----------------------------------------------------------------------------
module cnn_acc_sva #(
  parameter int FIFO_DEPTH = 16
)(
  input logic        clk,
  input logic        rst_n,
  // APB
  input logic        psel,
  input logic        penable,
  input logic        pready,
  input logic        pslverr,
  // AXI-Stream
  input logic        s_axis_tvalid,
  input logic        s_axis_tready,
  input logic        m_axis_tvalid,
  input logic        m_axis_tready,
  input logic [7:0]  m_axis_tdata,
  input logic        m_axis_tlast,
  // internal
  input logic        busy,
  input logic        frame_start,
  input logic        done_pulse,
  input logic        pool_valid,
  input logic        fifo_full,
  input logic        irq
);

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // ---------------- AXI-Stream master (DUT output) ----------------
  // ASSERT-01: once TVALID is high it stays high, with stable payload, until TREADY
  a_m_axis_hold: assert property (
    m_axis_tvalid && !m_axis_tready |=> m_axis_tvalid && $stable(m_axis_tdata)
                                        && $stable(m_axis_tlast))
    else $error("[SVA] M_AXIS payload changed / TVALID dropped before handshake");

  // ASSERT-02: no X on control outputs after reset
  a_no_x: assert property (!$isunknown({m_axis_tvalid, s_axis_tready, irq, pready, pslverr}))
    else $error("[SVA] X/Z on DUT control outputs");

  // ---------------- Flow control ----------------
  // ASSERT-03: the credit scheme must never push into a full FIFO
  a_fifo_no_overflow: assert property (pool_valid |-> !fifo_full)
    else $error("[SVA] output FIFO overflow");

  // ASSERT-04: pixels are only accepted while a frame is running
  a_tready_only_busy: assert property (s_axis_tready |-> busy)
    else $error("[SVA] S_AXIS TREADY asserted while not BUSY");

  // ---------------- Control ----------------
  // ASSERT-05: DONE is a single-cycle pulse and ends the frame
  a_done_pulse: assert property (done_pulse |=> !done_pulse && !busy)
    else $error("[SVA] done_pulse longer than 1 cycle or BUSY still high");

  // ASSERT-06: a frame start makes the DUT busy on the next cycle
  a_start_busy: assert property (frame_start |=> busy)
    else $error("[SVA] BUSY not set after frame_start");

  // ---------------- APB ----------------
  // ASSERT-07: zero-wait-state slave
  a_pready: assert property (pready)
    else $error("[SVA] PREADY low");

  // ASSERT-08: PSLVERR only during the ACCESS phase
  a_pslverr_phase: assert property (pslverr |-> psel && penable)
    else $error("[SVA] PSLVERR outside ACCESS phase");

  // ---------------- Coverage of interesting situations ----------------
  c_out_backpressure : cover property (m_axis_tvalid && !m_axis_tready);
  c_in_stall         : cover property (busy && s_axis_tvalid && !s_axis_tready);
  c_fifo_full        : cover property (fifo_full);
  c_last_under_bp    : cover property (m_axis_tvalid && m_axis_tlast && !m_axis_tready);
  c_frame_done       : cover property (done_pulse);

endmodule : cnn_acc_sva

// Bind into every instance of the top
bind cnn_acc_top cnn_acc_sva #(.FIFO_DEPTH(FIFO_DEPTH)) u_sva (.*);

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
  input logic        start_pulse,
  input logic        frame_start,
  input logic        abort_set,
  input logic        flush,
  input logic        done_pulse,
  input logic        pool_valid,
  input logic        fifo_full,
  input logic        irq
);

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // ---------------- AXI-Stream master (DUT output) ----------------
  // ASSERT-01: once TVALID is high it stays high, with stable payload, until TREADY
  //            (the only exception is a flush: ABORT drops the queued beats)
  a_m_axis_hold: assert property (
    m_axis_tvalid && !m_axis_tready && !flush |=> m_axis_tvalid && $stable(m_axis_tdata)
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

  // ASSERT-09: ABORT returns the block to IDLE with both streams quiet
  a_abort_idle: assert property (
    abort_set |=> !busy && !m_axis_tvalid && !s_axis_tready && !pool_valid)
    else $error("[SVA] DUT not idle/flushed one cycle after ABORT");

  // ASSERT-10: the datapath only pushes results while a frame is running
  //            (catches pixels left in the pipeline by an abort)
  a_push_only_busy: assert property (pool_valid |-> busy)
    else $error("[SVA] datapath push while not BUSY");

  // ASSERT-10b: the output stream is empty whenever the block is IDLE
  a_out_only_busy: assert property (m_axis_tvalid |-> busy)
    else $error("[SVA] M_AXIS TVALID while not BUSY");

  // ASSERT-11: ABORT and DONE never happen in the same cycle
  a_abort_not_done: assert property (!(abort_set && done_pulse))
    else $error("[SVA] abort_set and done_pulse together");

  // ASSERT-12: a frame start always flushes the datapath
  a_start_flush: assert property (frame_start |-> flush)
    else $error("[SVA] frame_start without flush");

  // ASSERT-13: no needless stall - while the output FIFO is empty an offered
  //            input pixel is accepted in the same cycle (1 pixel / clock).
  //            The TB never offers more than W*H beats, so !all_in holds.
  a_full_rate: assert property (
    busy && s_axis_tvalid && !m_axis_tvalid && !abort_set |-> s_axis_tready)
    else $error("[SVA] input stalled although the output path is free");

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
  c_abort_mid_input  : cover property (abort_set && s_axis_tvalid);
  c_abort_fifo_busy  : cover property (abort_set && m_axis_tvalid && !m_axis_tready);
  c_abort_pipe_busy  : cover property (abort_set && pool_valid);
  c_start_after_abort: cover property (abort_set ##[1:$] frame_start);

endmodule : cnn_acc_sva

// The bind statement lives in tb_top (a bind in compilation-unit scope is
// not guaranteed to be elaborated by every simulator).

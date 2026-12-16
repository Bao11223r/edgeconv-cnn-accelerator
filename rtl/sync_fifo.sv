//-----------------------------------------------------------------------------
// File        : sync_fifo.sv
// Project     : EdgeConv - CNN Conv3x3/ReLU/MaxPool accelerator
// Description : Synchronous first-word-fall-through FIFO.
//   rdata is valid whenever !empty; pop advances the read pointer.
//   Push on full / pop on empty are ignored (and flagged by SVA in the TB).
//-----------------------------------------------------------------------------
module sync_fifo #(
  parameter int WIDTH = 9,
  parameter int DEPTH = 16          // must be a power of 2
)(
  input  logic                       clk,
  input  logic                       rst_n,
  input  logic                       clr,      // synchronous flush
  input  logic                       push,
  input  logic [WIDTH-1:0]           wdata,
  input  logic                       pop,
  output logic [WIDTH-1:0]           rdata,
  output logic                       full,
  output logic                       empty,
  output logic [$clog2(DEPTH):0]     count
);

  localparam int AW = $clog2(DEPTH);

  logic [WIDTH-1:0] mem [DEPTH];
  logic [AW:0]      wptr, rptr;       // extra MSB distinguishes full/empty
  logic             do_push, do_pop;

  // Overflow / underflow guards. In cnn_acc_top the credit check makes push
  // on full impossible (SVA a_fifo_no_overflow) and pop is TREADY & TVALID,
  // TVALID = !empty, so the guard rows are unreachable: excluded from code
  // coverage, kept in the RTL for safety when the FIFO is reused.
  // coverage off
  assign do_push = push && !full;
  assign do_pop  = pop  && !empty;
  // coverage on

  assign empty = (wptr == rptr);
  assign full  = (wptr[AW] != rptr[AW]) && (wptr[AW-1:0] == rptr[AW-1:0]);
  assign count = wptr - rptr;
  assign rdata = mem[rptr[AW-1:0]];

  always_ff @(posedge clk) begin
    if (do_push) mem[wptr[AW-1:0]] <= wdata;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wptr <= '0;
      rptr <= '0;
    end else if (clr) begin
      wptr <= '0;
      rptr <= '0;
    end else begin
      if (do_push) wptr <= wptr + 1'b1;
      if (do_pop)  rptr <= rptr + 1'b1;
    end
  end

endmodule : sync_fifo

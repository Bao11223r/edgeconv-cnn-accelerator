//-----------------------------------------------------------------------------
// File        : cnn_scoreboard.svh
// Description : In-order scoreboard. Compares every beat observed on M_AXIS
//               (act_mbx) with the golden model output (exp_mbx):
//               TDATA and TLAST must both match.
//-----------------------------------------------------------------------------
class cnn_scoreboard;

  mailbox #(axis_beat) exp_mbx;     // from reference model
  mailbox #(axis_beat) act_mbx;     // from output monitor

  int unsigned n_match;
  int unsigned n_mismatch;
  int unsigned max_err_print = 10;

  task run();
    axis_beat act, exp;
    forever begin
      act_mbx.get(act);
      // The expected value can arrive after the actual one: the model
      // needs the whole input frame, the DUT streams with low latency.
      exp_mbx.get(exp);
      if (act.data === exp.data && act.last === exp.last) begin
        n_match++;
      end else begin
        n_mismatch++;
        if (n_mismatch <= max_err_print)
          tb_log::error("SCB", $sformatf("MISMATCH out[%0d]: act data=0x%02h last=%0b | exp data=0x%02h last=%0b",
                                         exp.idx, act.data, act.last, exp.data, exp.last));
      end
    end
  endtask

  // Number of beats still waiting on either side
  function int unsigned pending();
    return exp_mbx.num() + act_mbx.num();
  endfunction

  function void report();
    $display("[SCB] ---------------------------------------------");
    $display("[SCB]  matched beats    : %0d", n_match);
    $display("[SCB]  mismatched beats : %0d", n_mismatch);
    $display("[SCB]  pending exp/act  : %0d/%0d", exp_mbx.num(), act_mbx.num());
    $display("[SCB] ---------------------------------------------");
  endfunction

endclass : cnn_scoreboard

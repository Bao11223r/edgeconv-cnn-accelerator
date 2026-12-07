//-----------------------------------------------------------------------------
// File        : tb_log.svh
// Description : Minimal reporting utility shared by all TB components.
//               Every check failure goes through tb_log::error() so the
//               final PASS/FAIL verdict counts all of them.
//-----------------------------------------------------------------------------
class tb_log;

  static int unsigned n_err  = 0;
  static int unsigned n_warn = 0;
  static int unsigned max_err = 50;   // stop simulation after this many errors

  static function void info(string id, string msg);
    $display("[%0t] INFO  [%s] %s", $time, id, msg);
  endfunction

  static function void warn(string id, string msg);
    n_warn++;
    $display("[%0t] WARN  [%s] %s", $time, id, msg);
  endfunction

  static function void error(string id, string msg);
    n_err++;
    $display("[%0t] ERROR [%s] %s", $time, id, msg);
    if (n_err >= max_err) begin
      $display("[%0t] FATAL [TB_LOG] too many errors (%0d), stopping", $time, n_err);
      $finish;
    end
  endfunction

  static function void check(bit cond, string id, string msg);
    if (!cond) error(id, msg);
  endfunction

endclass : tb_log

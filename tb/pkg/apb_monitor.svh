//-----------------------------------------------------------------------------
// File        : apb_monitor.svh
// Description : Passive APB monitor. Captures every completed transfer and
//               forwards it to the coverage collector.
//-----------------------------------------------------------------------------
class apb_txn;
  bit [7:0]  addr;
  bit        write;
  bit [31:0] data;
  bit        slverr;

  function string sprint();
    return $sformatf("%s addr=0x%02h data=0x%08h err=%0b",
                     write ? "WR" : "RD", addr, data, slverr);
  endfunction
endclass : apb_txn

class apb_monitor;

  virtual apb_if   vif;
  mailbox #(apb_txn) ap;            // analysis port -> coverage
  int unsigned     n_txn;
  bit              verbose = 0;

  function new(virtual apb_if vif);
    this.vif = vif;
    this.ap  = new();
  endfunction

  task run();
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n && vif.mon_cb.psel && vif.mon_cb.penable && vif.mon_cb.pready) begin
        apb_txn t = new();
        t.addr   = vif.mon_cb.paddr;
        t.write  = vif.mon_cb.pwrite;
        t.data   = vif.mon_cb.pwrite ? vif.mon_cb.pwdata : vif.mon_cb.prdata;
        t.slverr = vif.mon_cb.pslverr;
        n_txn++;
        if (verbose) $display("[APB_MON] %t %s", $time, t.sprint());
        void'(ap.try_put(t));
      end
    end
  endtask

endclass : apb_monitor

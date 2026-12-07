//-----------------------------------------------------------------------------
// File        : apb_master.svh
// Description : APB3 master driver (BFM-style class). Provides blocking
//               write/read tasks plus self-checking helpers.
//-----------------------------------------------------------------------------
class apb_master;

  virtual apb_if vif;
  string         name = "APB_MST";
  semaphore      bus_lock;            // serialize concurrent callers

  function new(virtual apb_if vif);
    this.vif      = vif;
    this.bus_lock = new(1);
  endfunction

  task reset_bus();
    vif.init();
  endtask

  // ---------------------------------------------------------------------------
  // Basic transfers: SETUP phase -> ACCESS phase -> wait PREADY
  // ---------------------------------------------------------------------------
  task write(bit [7:0] addr, bit [31:0] data, output bit slverr);
    bus_lock.get();
    @(vif.drv_cb);
    vif.drv_cb.psel    <= 1'b1;
    vif.drv_cb.penable <= 1'b0;
    vif.drv_cb.pwrite  <= 1'b1;
    vif.drv_cb.paddr   <= addr;
    vif.drv_cb.pwdata  <= data;
    @(vif.drv_cb);
    vif.drv_cb.penable <= 1'b1;
    do @(vif.drv_cb); while (vif.drv_cb.pready !== 1'b1);
    slverr = vif.drv_cb.pslverr;
    vif.drv_cb.psel    <= 1'b0;
    vif.drv_cb.penable <= 1'b0;
    bus_lock.put();
  endtask

  task read(bit [7:0] addr, output bit [31:0] data, output bit slverr);
    bus_lock.get();
    @(vif.drv_cb);
    vif.drv_cb.psel    <= 1'b1;
    vif.drv_cb.penable <= 1'b0;
    vif.drv_cb.pwrite  <= 1'b0;
    vif.drv_cb.paddr   <= addr;
    @(vif.drv_cb);
    vif.drv_cb.penable <= 1'b1;
    do @(vif.drv_cb); while (vif.drv_cb.pready !== 1'b1);
    data   = vif.drv_cb.prdata;
    slverr = vif.drv_cb.pslverr;
    vif.drv_cb.psel    <= 1'b0;
    vif.drv_cb.penable <= 1'b0;
    bus_lock.put();
  endtask

  // ---------------------------------------------------------------------------
  // Convenience wrappers that flag unexpected PSLVERR
  // ---------------------------------------------------------------------------
  task wr(bit [7:0] addr, bit [31:0] data, bit exp_err = 0);
    bit err;
    write(addr, data, err);
    if (err !== exp_err)
      tb_log::error(name, $sformatf("WRITE 0x%02h=0x%08h : PSLVERR=%0b, expected %0b",
                                    addr, data, err, exp_err));
  endtask

  task rd(bit [7:0] addr, output bit [31:0] data, input bit exp_err = 0);
    bit err;
    read(addr, data, err);
    if (err !== exp_err)
      tb_log::error(name, $sformatf("READ 0x%02h : PSLVERR=%0b, expected %0b",
                                    addr, err, exp_err));
  endtask

  // Read and compare under a mask
  task rd_check(bit [7:0] addr, bit [31:0] exp, bit [31:0] mask = '1, string tag = "");
    bit [31:0] data;
    rd(addr, data);
    if ((data & mask) !== (exp & mask))
      tb_log::error(name, $sformatf("%s REG 0x%02h : got 0x%08h, exp 0x%08h (mask 0x%08h)",
                                    tag, addr, data, exp, mask));
  endtask

endclass : apb_master

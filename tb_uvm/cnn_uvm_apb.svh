//-----------------------------------------------------------------------------
// File        : cnn_uvm_apb.svh
// Description : APB3 UVM agent (item, driver, monitor, agent) and the
//               register-layer adapter.
//-----------------------------------------------------------------------------

class cnn_apb_item extends uvm_sequence_item;
  rand bit [7:0]  addr;
  rand bit [31:0] data;
  rand bit        write;
  bit             slverr;

  `uvm_object_utils_begin(cnn_apb_item)
    `uvm_field_int(addr,   UVM_ALL_ON)
    `uvm_field_int(data,   UVM_ALL_ON)
    `uvm_field_int(write,  UVM_ALL_ON)
    `uvm_field_int(slverr, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "cnn_apb_item");
    super.new(name);
  endfunction
endclass : cnn_apb_item

// -----------------------------------------------------------------------------
class cnn_apb_driver extends uvm_driver #(cnn_apb_item);
  `uvm_component_utils(cnn_apb_driver)
  virtual apb_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "apb_vif", vif))
      `uvm_fatal("NOVIF", "apb_vif not set")
  endfunction

  // SETUP -> ACCESS -> wait PREADY. Read data and PSLVERR are returned in
  // the request item itself (the adapter has provides_responses = 0).
  task run_phase(uvm_phase phase);
    vif.init();
    forever begin
      seq_item_port.get_next_item(req);
      @(vif.drv_cb);
      vif.drv_cb.psel    <= 1'b1;
      vif.drv_cb.penable <= 1'b0;
      vif.drv_cb.pwrite  <= req.write;
      vif.drv_cb.paddr   <= req.addr;
      vif.drv_cb.pwdata  <= req.data;
      @(vif.drv_cb);
      vif.drv_cb.penable <= 1'b1;
      do @(vif.drv_cb); while (vif.drv_cb.pready !== 1'b1);
      if (!req.write) req.data = vif.drv_cb.prdata;
      req.slverr = vif.drv_cb.pslverr;
      vif.drv_cb.psel    <= 1'b0;
      vif.drv_cb.penable <= 1'b0;
      seq_item_port.item_done();
    end
  endtask
endclass : cnn_apb_driver

// -----------------------------------------------------------------------------
class cnn_apb_monitor extends uvm_monitor;
  `uvm_component_utils(cnn_apb_monitor)
  virtual apb_if                    vif;
  uvm_analysis_port #(cnn_apb_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "apb_vif", vif))
      `uvm_fatal("NOVIF", "apb_vif not set")
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n === 1'b1 && vif.mon_cb.psel && vif.mon_cb.penable && vif.mon_cb.pready) begin
        cnn_apb_item t = cnn_apb_item::type_id::create("t");
        t.addr   = vif.mon_cb.paddr;
        t.write  = vif.mon_cb.pwrite;
        t.data   = vif.mon_cb.pwrite ? vif.mon_cb.pwdata : vif.mon_cb.prdata;
        t.slverr = vif.mon_cb.pslverr;
        ap.write(t);
      end
    end
  endtask
endclass : cnn_apb_monitor

// -----------------------------------------------------------------------------
class cnn_apb_agent extends uvm_agent;
  `uvm_component_utils(cnn_apb_agent)
  uvm_sequencer #(cnn_apb_item) sqr;
  cnn_apb_driver                drv;
  cnn_apb_monitor               mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    sqr = uvm_sequencer #(cnn_apb_item)::type_id::create("sqr", this);
    drv = cnn_apb_driver::type_id::create("drv", this);
    mon = cnn_apb_monitor::type_id::create("mon", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass : cnn_apb_agent

// -----------------------------------------------------------------------------
class cnn_reg_adapter extends uvm_reg_adapter;
  `uvm_object_utils(cnn_reg_adapter)

  function new(string name = "cnn_reg_adapter");
    super.new(name);
    supports_byte_enable = 0;
    provides_responses   = 0;
  endfunction

  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    cnn_apb_item t = cnn_apb_item::type_id::create("t");
    t.write = (rw.kind == UVM_WRITE);
    t.addr  = rw.addr[7:0];
    t.data  = rw.data[31:0];
    return t;
  endfunction

  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    cnn_apb_item t;
    if (!$cast(t, bus_item)) `uvm_fatal("ADAPT", "not a cnn_apb_item")
    rw.kind   = t.write ? UVM_WRITE : UVM_READ;
    rw.addr   = t.addr;
    rw.data   = t.data;
    rw.status = t.slverr ? UVM_NOT_OK : UVM_IS_OK;
  endfunction
endclass : cnn_reg_adapter

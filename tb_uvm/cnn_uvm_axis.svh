//-----------------------------------------------------------------------------
// File        : cnn_uvm_axis.svh
// Description : AXI4-Stream UVM components
//   cnn_axis_item      : one beat + idle cycles before it
//   cnn_axis_src_*     : sequencer-driven source on the DUT slave port
//   cnn_axis_sink      : TREADY generator with a ready_pct knob
//   cnn_axis_monitor   : passive, publishes accepted beats (axis_beat)
//   cnn_axis_frame_seq : one image frame from a cnn_frame_cfg
//-----------------------------------------------------------------------------

class cnn_axis_item extends uvm_sequence_item;
  rand bit [7:0]    data;
  rand bit          last;
  rand int unsigned idle;          // TVALID-low cycles before this beat

  constraint c_idle { idle inside {[0:3]}; }

  `uvm_object_utils_begin(cnn_axis_item)
    `uvm_field_int(data, UVM_ALL_ON)
    `uvm_field_int(last, UVM_ALL_ON)
    `uvm_field_int(idle, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "cnn_axis_item");
    super.new(name);
  endfunction
endclass : cnn_axis_item

// -----------------------------------------------------------------------------
class cnn_axis_src_driver extends uvm_driver #(cnn_axis_item);
  `uvm_component_utils(cnn_axis_src_driver)
  virtual axis_if #(8) vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual axis_if #(8))::get(this, "", "s_vif", vif))
      `uvm_fatal("NOVIF", "s_vif not set")
  endfunction

  event flush_ev;
  bit   hold;                     // set by drop_beat(), cleared by release_hold()

  // The drive loop can be killed by drop_beat() (ABORT / reset tests): the beat
  // in progress is dropped without item_done, the test calls stop_sequences()
  // on the sequencer, then release_hold() lets the driver ask for items again.
  task run_phase(uvm_phase phase);
    vif.tvalid = 1'b0;
    vif.tdata  = '0;
    vif.tlast  = 1'b0;
    forever begin
      fork
        drive_loop();
        @flush_ev;
      join_any
      disable fork;
      vif.src_cb.tvalid <= 1'b0;
      vif.src_cb.tlast  <= 1'b0;
      wait (!hold);               // no get_next_item() before stop_sequences()
    end
  endtask

  // Kill the beat in progress. The caller must then call stop_sequences()
  // on the sequencer and release_hold() here, in that order.
  task drop_beat();
    hold = 1;
    -> flush_ev;
    @(vif.src_cb);
  endtask

  function void release_hold();
    hold = 0;
  endfunction

  task drive_loop();
    forever begin
      seq_item_port.get_next_item(req);
      if (req.idle != 0) begin
        vif.src_cb.tvalid <= 1'b0;
        repeat (req.idle) @(vif.src_cb);
      end
      vif.src_cb.tvalid <= 1'b1;
      vif.src_cb.tdata  <= req.data;
      vif.src_cb.tlast  <= req.last;
      do @(vif.src_cb); while (vif.src_cb.tready !== 1'b1);
      // drop TVALID unless the next beat is already waiting
      if (!seq_item_port.has_do_available()) vif.src_cb.tvalid <= 1'b0;
      seq_item_port.item_done();
    end
  endtask
endclass : cnn_axis_src_driver

// -----------------------------------------------------------------------------
class cnn_axis_sink extends uvm_component;
  `uvm_component_utils(cnn_axis_sink)
  virtual axis_if #(8) vif;
  int unsigned         ready_pct = 100;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual axis_if #(8))::get(this, "", "m_vif", vif))
      `uvm_fatal("NOVIF", "m_vif not set")
  endfunction

  task run_phase(uvm_phase phase);
    vif.tready = 1'b0;
    forever begin
      @(vif.sink_cb);
      vif.sink_cb.tready <= ($urandom_range(0, 99) < ready_pct);
    end
  endtask
endclass : cnn_axis_sink

// -----------------------------------------------------------------------------
class cnn_axis_monitor extends uvm_monitor;
  `uvm_component_utils(cnn_axis_monitor)
  virtual axis_if #(8)           vif;
  string                         vif_name = "s_vif";
  uvm_analysis_port #(axis_beat) ap;
  int unsigned                   beat_idx, n_beats;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual axis_if #(8))::get(this, "", vif_name, vif))
      `uvm_fatal("NOVIF", {vif_name, " not set"})
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n !== 1'b1) begin
        beat_idx = 0;
        continue;
      end
      if (vif.mon_cb.tvalid === 1'b1 && vif.mon_cb.tready === 1'b1) begin
        axis_beat b = new();
        b.data = vif.mon_cb.tdata;
        b.last = vif.mon_cb.tlast;
        b.idx  = beat_idx++;
        n_beats++;
        ap.write(b);
      end
    end
  endtask
endclass : cnn_axis_monitor

// -----------------------------------------------------------------------------
class cnn_axis_frame_seq extends uvm_sequence #(cnn_axis_item);
  `uvm_object_utils(cnn_axis_frame_seq)
  cnn_frame_cfg cfg;
  int unsigned  idle_pct = 0;         // % of beats preceded by a 1..3 cycle gap

  function new(string name = "cnn_axis_frame_seq");
    super.new(name);
  endfunction

  task body();
    int n        = cfg.pixels.size();
    int last_idx = (cfg.tlast_mode == TL_EARLY)   ? n - 2 :
                   (cfg.tlast_mode == TL_MISSING) ? -1 : n - 1;
    for (int i = 0; i < n; i++) begin
      cnn_axis_item it  = cnn_axis_item::type_id::create("it");
      bit           gap = ($urandom_range(0, 99) < idle_pct);
      bit [7:0]     pix = cfg.pixels[i];
      bit           lst = (i == last_idx);
      start_item(it);
      if (!it.randomize() with { data == pix;  last == lst;
                                 gap  -> idle >= 1;
                                 !gap -> idle == 0; })
        `uvm_error("SEQ", "randomize failed")
      finish_item(it);
    end
  endtask
endclass : cnn_axis_frame_seq

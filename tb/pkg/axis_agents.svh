//-----------------------------------------------------------------------------
// File        : axis_agents.svh
// Description : AXI4-Stream verification components
//   - axis_beat        : transaction (one TDATA/TLAST beat)
//   - axis_src_driver  : drives frames into the DUT slave port with
//                        random TVALID gaps (idle_pct knob)
//   - axis_sink_driver : drives TREADY on the DUT master port with random
//                        back-pressure (ready_pct knob)
//   - axis_monitor     : passive, publishes accepted beats to a mailbox
//-----------------------------------------------------------------------------

class axis_beat;
  bit [7:0]    data;
  bit          last;
  int unsigned idx;      // beat index inside the frame (set by monitor)

  function string sprint();
    return $sformatf("beat[%0d] data=0x%02h last=%0b", idx, data, last);
  endfunction
endclass : axis_beat

// =============================================================================
class axis_src_driver;

  virtual axis_if #(8) vif;
  int unsigned idle_pct = 0;        // probability (%) of a 1..3 cycle gap
  int unsigned n_beats;

  function new(virtual axis_if #(8) vif);
    this.vif = vif;
  endfunction

  task reset_bus();
    vif.tvalid = 1'b0;
    vif.tdata  = '0;
    vif.tlast  = 1'b0;
  endtask

  // Send a complete frame. TLAST is placed on the last pixel unless
  // error injection moves it one beat early or removes it.
  task send_frame(cnn_frame_cfg cfg);
    int unsigned n = cfg.pixels.size();
    int          last_idx = (cfg.tlast_mode == TL_EARLY)   ? int'(n) - 2 :
                            (cfg.tlast_mode == TL_MISSING) ? -1 : int'(n) - 1;
    @(vif.src_cb);
    for (int unsigned i = 0; i < n; i++) begin
      if (idle_pct != 0 && $urandom_range(0, 99) < idle_pct) begin
        vif.src_cb.tvalid <= 1'b0;
        repeat ($urandom_range(1, 3)) @(vif.src_cb);
      end
      vif.src_cb.tvalid <= 1'b1;
      vif.src_cb.tdata  <= cfg.pixels[i];
      vif.src_cb.tlast  <= (int'(i) == last_idx);
      do @(vif.src_cb); while (vif.src_cb.tready !== 1'b1);
      n_beats++;
    end
    vif.src_cb.tvalid <= 1'b0;
    vif.src_cb.tlast  <= 1'b0;
  endtask

  // Used after a send_frame() thread was killed (abort / reset tests)
  task idle_bus();
    @(vif.src_cb);
    vif.src_cb.tvalid <= 1'b0;
    vif.src_cb.tlast  <= 1'b0;
  endtask

endclass : axis_src_driver

// =============================================================================
class axis_sink_driver;

  virtual axis_if #(8) vif;
  int unsigned ready_pct = 100;     // probability (%) TREADY is high
  bit          stop_flag;

  function new(virtual axis_if #(8) vif);
    this.vif = vif;
  endfunction

  task reset_bus();
    vif.tready = 1'b0;
  endtask

  task run();
    forever begin
      @(vif.sink_cb);
      vif.sink_cb.tready <= ($urandom_range(0, 99) < ready_pct);
    end
  endtask

endclass : axis_sink_driver

// =============================================================================
class axis_monitor;

  virtual axis_if #(8) vif;
  string               name;
  mailbox #(axis_beat) ap;          // analysis port
  int unsigned         beat_idx;    // restarts after TLAST
  int unsigned         n_beats;
  int unsigned         n_stall;     // cycles with TVALID && !TREADY
  bit                  mute;        // 1: count only, do not publish beats
  // per-frame timing (clock cycles counted by the monitor)
  longint unsigned     cyc;
  longint unsigned     first_cyc, last_cyc;
  int unsigned         frame_stall;

  function new(string name, virtual axis_if #(8) vif);
    this.name = name;
    this.vif  = vif;
    this.ap   = new();
  endfunction

  task run();
    forever begin
      @(vif.mon_cb);
      cyc++;
      if (!vif.rst_n) begin
        beat_idx = 0;
        continue;
      end
      if (vif.mon_cb.tvalid === 1'b1 && vif.mon_cb.tready !== 1'b1) begin
        n_stall++;
        frame_stall++;
      end
      if (vif.mon_cb.tvalid === 1'b1 && vif.mon_cb.tready === 1'b1) begin
        axis_beat b = new();
        b.data = vif.mon_cb.tdata;
        b.last = vif.mon_cb.tlast;
        if (beat_idx == 0) first_cyc = cyc;
        last_cyc = cyc;
        b.idx  = beat_idx++;
        n_beats++;
        if (!mute) ap.put(b);
      end
    end
  endtask

  // Called by the environment at frame boundaries
  function void new_frame();
    beat_idx    = 0;
    frame_stall = 0;
  endfunction

  function int unsigned frame_beats();
    return beat_idx;
  endfunction

endclass : axis_monitor

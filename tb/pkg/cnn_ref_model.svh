//-----------------------------------------------------------------------------
// File        : cnn_ref_model.svh
// Description : Untimed golden model of the accelerator.
//   For each frame it receives the programmed configuration (cfg_mbx) and
//   the pixels actually observed on S_AXIS (in_mbx), computes
//       conv3x3 (valid) -> +bias -> ReLU -> >>shift -> sat(255) -> [maxpool]
//   and publishes the expected output beats to the scoreboard (exp_mbx).
//-----------------------------------------------------------------------------
class cnn_ref_model;

  mailbox #(cnn_frame_cfg) cfg_mbx;
  mailbox #(axis_beat)     in_mbx;    // from input monitor
  mailbox #(axis_beat)     exp_mbx;   // to scoreboard
  cnn_coverage             cov;       // optional, for pixel-kind coverage

  function new();
    cfg_mbx = new();
    exp_mbx = new();
  endfunction

  // ---------------------------------------------------------------------------
  // Pure functions (also usable directly by tests)
  // ---------------------------------------------------------------------------
  static function int conv_at(cnn_frame_cfg cfg, const ref bit [7:0] img[$], input int r, input int c);
    int acc = cfg.bias;
    for (int i = 0; i < 9; i++)
      acc += int'(cfg.kernel[i]) * int'(img[(r + i / 3) * cfg.width + (c + i % 3)]);
    return acc;
  endfunction

  static function bit [7:0] relu_quant(int acc, bit [4:0] shift, output pix_kind_e kind);
    int v;
    if (acc < 0) begin
      kind = PIX_RELU_ZERO;
      return 8'd0;
    end
    v = acc >>> shift;
    if (v > 255) begin
      kind = PIX_SATURATED;
      return 8'd255;
    end
    kind = PIX_NORMAL;
    return v[7:0];
  endfunction

  function void compute(cnn_frame_cfg cfg, const ref bit [7:0] img[$], ref axis_beat q[$]);
    int        oh = cfg.conv_h();
    int        ow = cfg.conv_w();
    bit [7:0]  fmap[][];          // conv + relu + quant feature map
    pix_kind_e kind;
    axis_beat  b;

    fmap = new[oh];
    foreach (fmap[r]) fmap[r] = new[ow];

    for (int r = 0; r < oh; r++)
      for (int c = 0; c < ow; c++) begin
        fmap[r][c] = relu_quant(conv_at(cfg, img, r, c), cfg.shift, kind);
        if (cov != null) cov.sample_pix(kind);
      end

    q.delete();
    if (!cfg.pool_en) begin
      for (int r = 0; r < oh; r++)
        for (int c = 0; c < ow; c++) begin
          b = new();
          b.data = fmap[r][c];
          q.push_back(b);
        end
    end else begin
      for (int r = 0; r < oh / 2; r++)
        for (int c = 0; c < ow / 2; c++) begin
          bit [7:0] m = fmap[2*r][2*c];
          if (fmap[2*r][2*c+1]   > m) m = fmap[2*r][2*c+1];
          if (fmap[2*r+1][2*c]   > m) m = fmap[2*r+1][2*c];
          if (fmap[2*r+1][2*c+1] > m) m = fmap[2*r+1][2*c+1];
          b = new();
          b.data = m;
          q.push_back(b);
        end
    end
    foreach (q[i]) begin
      q[i].idx  = i;
      q[i].last = (i == q.size() - 1);
    end
  endfunction

  // ---------------------------------------------------------------------------
  // Main thread
  // ---------------------------------------------------------------------------
  task run();
    cnn_frame_cfg cfg;
    axis_beat     beat, exp_q[$];
    bit [7:0]     img[$];
    forever begin
      cfg_mbx.get(cfg);
      img.delete();
      repeat (cfg.num_in()) begin
        in_mbx.get(beat);
        img.push_back(beat.data);
      end
      compute(cfg, img, exp_q);
      foreach (exp_q[i]) exp_mbx.put(exp_q[i]);
    end
  endtask

endclass : cnn_ref_model

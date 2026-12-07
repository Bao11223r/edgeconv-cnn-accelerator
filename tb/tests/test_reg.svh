//-----------------------------------------------------------------------------
// File        : test_reg.svh
// Description : Register-level tests (VPlan REG-xx)
//   test_reg_reset : reset values of all registers          (REG-01)
//   test_reg_rw    : RW / RO / reserved bits / PSLVERR       (REG-02..05)
//-----------------------------------------------------------------------------

// -----------------------------------------------------------------------------
class test_reg_reset extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_reg_reset"; endfunction

  virtual task body();
    env.apb.rd_check(REG_CTRL,     32'h0, '1, "RST");
    env.apb.rd_check(REG_STATUS,   32'h0, '1, "RST");
    env.apb.rd_check(REG_IMG_SIZE, 32'h0, '1, "RST");
    env.apb.rd_check(REG_KERNEL0,  32'h0, '1, "RST");
    env.apb.rd_check(REG_KERNEL1,  32'h0, '1, "RST");
    env.apb.rd_check(REG_KERNEL2,  32'h0, '1, "RST");
    env.apb.rd_check(REG_BIAS,     32'h0, '1, "RST");
    env.apb.rd_check(REG_QUANT,    32'h0, '1, "RST");
    env.apb.rd_check(REG_IRQ_STAT, 32'h0, '1, "RST");
    env.apb.rd_check(REG_PIX_IN,   32'h0, '1, "RST");
    env.apb.rd_check(REG_PIX_OUT,  32'h0, '1, "RST");
    env.apb.rd_check(REG_VERSION,  EXP_VERSION, '1, "RST");
    tb_log::check(env.apb_vif.irq === 1'b0, "TEST", "IRQ must be low after reset");
  endtask
endclass : test_reg_reset

// -----------------------------------------------------------------------------
class test_reg_rw extends cnn_base_test;
  function new(cnn_env env); super.new(env); name = "test_reg_rw"; endfunction

  typedef struct { bit [7:0] addr; bit [31:0] mask; } rw_reg_t;

  virtual task body();
    rw_reg_t   rw_regs[$];
    bit [7:0]  ro_regs[$];
    bit [7:0]  bad_addr[$];
    bit [31:0] wdata, rdata, orig_val;
    int unsigned iters = get_int_arg("ITERS", 20);

    // RW registers and their implemented bits (CTRL.START reads as 0)
    rw_regs = { rw_reg_t'{REG_CTRL,     32'h0000_0006},
                rw_reg_t'{REG_IMG_SIZE, 32'h00FF_00FF},
                rw_reg_t'{REG_KERNEL0,  32'hFFFF_FFFF},
                rw_reg_t'{REG_KERNEL1,  32'hFFFF_FFFF},
                rw_reg_t'{REG_KERNEL2,  32'h0000_00FF},
                rw_reg_t'{REG_QUANT,    32'h0000_001F} };
    ro_regs  = {REG_STATUS, REG_PIX_IN, REG_PIX_OUT, REG_VERSION};
    bad_addr = {8'h30, 8'h40, 8'h80, 8'hFC, 8'h01, 8'h02, 8'h03, 8'h0D, 8'h2E};

    // ---- REG-02: RW registers, random data, START bit forced to 0 ----
    repeat (iters) begin
      foreach (rw_regs[i]) begin
        wdata = $urandom();
        if (rw_regs[i].addr == REG_CTRL) wdata[CTRL_START] = 1'b0;
        env.apb.wr(rw_regs[i].addr, wdata);
        env.apb.rd_check(rw_regs[i].addr, wdata & rw_regs[i].mask, '1, "RW");
      end
      // BIAS reads back sign-extended
      wdata = $urandom();
      env.apb.wr(REG_BIAS, wdata);
      env.apb.rd_check(REG_BIAS, {{16{wdata[15]}}, wdata[15:0]}, '1, "BIAS_SEXT");
    end

    // ---- REG-03: RO registers ignore writes, no error ----
    foreach (ro_regs[i]) begin
      env.apb.rd(ro_regs[i], orig_val);
      env.apb.wr(ro_regs[i], ~orig_val);
      env.apb.rd_check(ro_regs[i], orig_val, '1, "RO");
    end

    // ---- REG-04: unmapped / misaligned -> PSLVERR, RDATA = 0 ----
    foreach (bad_addr[i]) begin
      env.apb.wr(bad_addr[i], $urandom(), 1'b1);
      env.apb.rd(bad_addr[i], rdata, 1'b1);
      tb_log::check(rdata == 32'h0, "TEST",
                    $sformatf("PRDATA=0x%08h on bad addr 0x%02h", rdata, bad_addr[i]));
    end

    // ---- REG-05: IRQ_STAT write-0 has no effect ----
    env.apb.wr(REG_IRQ_STAT, 32'h0);
    env.apb.rd_check(REG_IRQ_STAT, 32'h0, '1, "IRQ_W0");

    // leave CTRL clean
    env.apb.wr(REG_CTRL, 32'h0);
  endtask
endclass : test_reg_rw

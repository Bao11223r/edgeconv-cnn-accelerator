//-----------------------------------------------------------------------------
// File        : cnn_uvm_regs.svh
// Description : UVM register model (RAL) of the EdgeConv register map.
//   Fields set by hardware (STATUS, IRQ_STAT, counters) are volatile, so the
//   mirror does not check them; tests read and compare them explicitly.
//   CTRL.START and CTRL.ABORT are write-only pulses (read as 0).
//-----------------------------------------------------------------------------

class cnn_reg extends uvm_reg;
  `uvm_object_utils(cnn_reg)

  function new(string name = "cnn_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  function uvm_reg_field add(string name, int unsigned size, int unsigned lsb,
                             string access, bit volatile_f = 0,
                             uvm_reg_data_t reset = 0);
    uvm_reg_field f = uvm_reg_field::type_id::create(name);
    f.configure(this, size, lsb, access, volatile_f, reset, 1, (access == "RW"), 0);
    return f;
  endfunction
endclass : cnn_reg

// -----------------------------------------------------------------------------
class cnn_reg_block extends uvm_reg_block;
  `uvm_object_utils(cnn_reg_block)

  cnn_reg ctrl, status, img_size, kernel0, kernel1, kernel2, bias, quant,
          irq_stat, pix_in, pix_out, version;

  function new(string name = "cnn_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  // Map rights are RW for every register (an APB write to a read-only
  // register is legal and ignored); field access policies say the rest.
  local function cnn_reg mk(string name, uvm_reg_addr_t offset);
    cnn_reg r = cnn_reg::type_id::create(name);
    r.configure(this);
    default_map.add_reg(r, offset, "RW");
    return r;
  endfunction

  virtual function void build();
    default_map = create_map("map", 0, 4, UVM_LITTLE_ENDIAN);

    ctrl     = mk("CTRL",     'h00);
    void'(ctrl.add("START",   1, 0, "WO"));
    void'(ctrl.add("POOL_EN", 1, 1, "RW"));
    void'(ctrl.add("IRQ_EN",  1, 2, "RW"));
    void'(ctrl.add("ABORT",   1, 3, "WO"));

    status   = mk("STATUS",   'h04);
    void'(status.add("BUSY",      1, 0, "RO", 1));
    void'(status.add("DONE",      1, 1, "RO", 1));
    void'(status.add("ERR_CFG",   1, 2, "RO", 1));
    void'(status.add("ERR_TLAST", 1, 3, "RO", 1));
    void'(status.add("ABORTED",   1, 4, "RO", 1));

    img_size = mk("IMG_SIZE", 'h08);
    void'(img_size.add("WIDTH",  8, 0,  "RW"));
    void'(img_size.add("HEIGHT", 8, 16, "RW"));

    kernel0  = mk("KERNEL0",  'h0C);
    kernel1  = mk("KERNEL1",  'h10);
    for (int i = 0; i < 4; i++) begin
      void'(kernel0.add($sformatf("K%0d", i),     8, 8 * i, "RW"));
      void'(kernel1.add($sformatf("K%0d", i + 4), 8, 8 * i, "RW"));
    end
    kernel2  = mk("KERNEL2",  'h14);
    void'(kernel2.add("K8", 8, 0, "RW"));

    bias     = mk("BIAS",     'h18);
    void'(bias.add("BIAS", 16, 0,  "RW"));
    void'(bias.add("SEXT", 16, 16, "RO", 1));      // sign extension of BIAS[15]

    quant    = mk("QUANT",    'h1C);
    void'(quant.add("SHIFT", 5, 0, "RW"));

    irq_stat = mk("IRQ_STAT", 'h20);
    void'(irq_stat.add("FRAME_DONE", 1, 0, "W1C", 1));

    pix_in   = mk("PIX_IN_CNT",  'h24);
    void'(pix_in.add("CNT",  32, 0, "RO", 1));
    pix_out  = mk("PIX_OUT_CNT", 'h28);
    void'(pix_out.add("CNT", 32, 0, "RO", 1));
    version  = mk("VERSION",     'h2C);
    void'(version.add("VERSION", 32, 0, "RO", 0, 32'h434E_0110));

    // CTRL.START would start frames during the bit-bash test, IRQ_STAT is
    // set by hardware: both get directed checks instead.
    uvm_resource_db #(bit)::set({"REG::", ctrl.get_full_name()},     "NO_REG_BIT_BASH_TEST", 1, this);
    uvm_resource_db #(bit)::set({"REG::", irq_stat.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
    lock_model();
  endfunction
endclass : cnn_reg_block

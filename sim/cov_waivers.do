# -----------------------------------------------------------------------------
# Code-coverage waivers for EdgeConv (applied by "make cov_report").
# Every entry is a toggle bit that cannot change for the default parameters
# (MAX_W = 128, H <= 255) or a constant output. Condition rows that cannot be
# hit with a legal APB master / with the credit check are excluded in the RTL
# with "coverage off" pragmas (apb_regfile.sv, sync_fifo.sv).
# -----------------------------------------------------------------------------

# PREADY is tied to 1 (zero-wait-state slave)
coverage exclude -scope /tb_top/dut           -togglenode pready -comment "constant 1: zero wait state"
coverage exclude -scope /tb_top/dut/u_regfile -togglenode pready -comment "constant 1: zero wait state"

# Input pixel counters: at most 128 x 255 = 32640 < 2^15 -> bit 15 never set
coverage exclude -scope /tb_top/dut/u_ctrl -togglenode {in_cnt[15]} {tot_in[15]} {pix_in_cnt[15]} -comment "max 32640 < 2^15"
coverage exclude -scope /tb_top/dut        -togglenode {pix_in_cnt[15]}                           -comment "max 32640 < 2^15"

# Output counters: at most 126 x 253 = 31878 < 2^15 -> bit 15 never set
coverage exclude -scope /tb_top/dut/u_ctrl -togglenode {exp_out[15]} {out_cnt[15]} {push_cnt[15]} {pix_out_cnt[15]} -comment "max 31878 < 2^15"
coverage exclude -scope /tb_top/dut        -togglenode {pix_out_cnt[15]}                                         -comment "max 31878 < 2^15"

# Pooled output count: at most 127 x 127 = 16129 < 2^14 (computed from any IMG_SIZE)
coverage exclude -scope /tb_top/dut/u_ctrl -togglenode {n_pool_q[15]} {n_pool_q[14]} -comment "max 16129 < 2^14"

# Column tags: MAX_W = 128 -> column index <= 127, bit 7 never set
coverage exclude -scope /tb_top/dut/u_linebuf    -togglenode {col[7]}                         -comment "MAX_W = 128"
coverage exclude -scope /tb_top/dut/u_mac        -togglenode {col1[7]} {col2[7]} {out_col[7]} -comment "MAX_W = 128"
coverage exclude -scope /tb_top/dut/u_relu_quant -togglenode {out_col[7]}                     -comment "MAX_W = 128"
coverage exclude -scope /tb_top/dut              -togglenode {acc_col[7]} {q_col[7]}          -comment "MAX_W = 128"

# ReLU output before saturation: acc <= 9*255*127 + 32767 = 324232 < 2^19
coverage exclude -scope /tb_top/dut/u_relu_quant -togglenode {shifted[23:19]} -comment "acc < 2^19 after ReLU"

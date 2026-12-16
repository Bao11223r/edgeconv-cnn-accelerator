# Verification Plan - EdgeConv

| ID | Hạng mục | Mô tả và tiêu chí đạt | Kiểm bằng | Test | Ưu tiên | Trạng thái |
| --- | --- | --- | --- | --- | --- | --- |
| REG-01 | Thanh ghi | Giá trị reset của 12 thanh ghi đúng spec, VERSION = 0x434E0110, irq = 0 | Test | test_reg_reset | P1 | Chưa chạy |
| REG-02 | Thanh ghi | Ghi/đọc ngẫu nhiên các thanh ghi RW, bit dự trữ đọc về 0 | Test + cg_apb.x_addr_dir | test_reg_rw | P1 | Chưa chạy |
| REG-03 | Thanh ghi | BIAS đọc về được mở rộng dấu 32 bit | Test | test_reg_rw | P2 | Chưa chạy |
| REG-04 | Thanh ghi | Ghi vào thanh ghi RO không đổi giá trị, không PSLVERR | Test | test_reg_rw | P2 | Chưa chạy |
| REG-05 | Thanh ghi | Địa chỉ ngoài bản đồ (0x30–0xFF) trả PSLVERR, PRDATA = 0 | Test + cg_apb.unmapped | test_reg_rw | P1 | Chưa chạy |
| REG-06 | Thanh ghi | Địa chỉ không chia hết cho 4 trả PSLVERR | Test + cg_apb.misalign | test_reg_rw | P2 | Chưa chạy |
| REG-07 | Thanh ghi | CTRL.START tự xóa, đọc về 0 | Test | test_reg_rw | P2 | Chưa chạy |
| REG-08 | APB | PREADY luôn 1; PSLVERR chỉ ở pha ACCESS | SVA a_pready, a_pslverr_phase | Mọi test | P1 | Chưa chạy |
| FUNC-01 | Tích chập | Kernel identity 8x8 ảnh ramp: ra đúng 6x6 pixel giữa | Scoreboard | test_smoke | P1 | Chưa chạy |
| FUNC-02 | Tích chập | Kernel mẫu box, Sobel-X, Laplace, sharpen đúng golden | Scoreboard + cp_kmode | test_kernels | P1 | Chưa chạy |
| FUNC-03 | Tích chập | Trọng số ngẫu nhiên toàn dải -128..127 | Scoreboard + cp_kmode | test_random | P1 | Chưa chạy |
| FUNC-04 | Tích chập | Bias âm, 0, dương (tới ±32767) | Scoreboard + cp_bias | test_random | P1 | Chưa chạy |
| FUNC-05 | Lượng tử | SHIFT = 0, 1–7, 8–31 | Scoreboard + cp_shift | test_random, test_saturation | P1 | Chưa chạy |
| FUNC-06 | ReLU | Tổng âm ra 0 | Scoreboard + cg_pix.RELU_ZERO | test_saturation | P1 | Chưa chạy |
| FUNC-07 | Bão hòa | Giá trị > 255 sau dịch ra 255 | Scoreboard + cg_pix.SATURATED | test_saturation | P1 | Chưa chạy |
| FUNC-08 | Tích chập | Cực trị bộ tích lũy (±127/-128 × 255, bias ±max) không tràn 24 bit | Scoreboard | test_saturation | P1 | Chưa chạy |
| FUNC-09 | Tích chập | Mẫu ảnh zero, full, ramp, checker, random | Scoreboard + cp_pat | test_random | P2 | Chưa chạy |
| FUNC-10 | Line buffer | Cửa sổ đúng tại biên dòng, không lẫn pixel dòng trước | Scoreboard | Mọi test có khung | P1 | Chưa chạy |
| FUNC-11 | Đầu ra | Số pixel ra = (W-2)(H-2); TLAST chỉ ở pixel cuối | Scoreboard + PIX_OUT_CNT | Mọi test có khung | P1 | Chưa chạy |
| POOL-01 | Max-pool | Mỗi pixel ra = max khối 2x2 | Scoreboard | test_pool | P1 | Chưa chạy |
| POOL-02 | Max-pool | Cột/hàng lẻ cuối bị bỏ (4 tổ hợp chẵn lẻ) | Scoreboard + x_pool_odd | test_pool | P1 | Chưa chạy |
| POOL-03 | Max-pool | Khung nhỏ nhất 4x4 ra 1 pixel | Scoreboard | test_pool, test_corner_size | P2 | Chưa chạy |
| POOL-04 | Max-pool | POOL_EN = 0: bypass, giữ nguyên feature map | Scoreboard + cp_pool | Mọi test có khung | P1 | Chưa chạy |
| POOL-05 | Max-pool | Pool kết hợp backpressure | Scoreboard + x_pool_bp | test_backpressure | P2 | Chưa chạy |
| SIZE-01 | Kích thước | 3x3: đúng 1 pixel ra | Scoreboard + cp_width.w_min | test_corner_size | P1 | Chưa chạy |
| SIZE-02 | Kích thước | W = 128 dùng hết RAM dòng | Scoreboard + cp_width.w_max | test_corner_size | P1 | Chưa chạy |
| SIZE-03 | Kích thước | H = 255 (giá trị thanh ghi lớn nhất) | Scoreboard + cp_height.h_large | test_corner_size | P2 | Chưa chạy |
| SIZE-04 | Kích thước | Ảnh hẹp 3x64 và ảnh dẹt 128x3 | Scoreboard | test_corner_size | P2 | Chưa chạy |
| FLOW-01 | Luồng | Backpressure M_AXIS 10–99% không mất/lặp dữ liệu | Scoreboard + cp_ready + c_out_backpressure | test_backpressure | P1 | Chưa chạy |
| FLOW-02 | Luồng | Khoảng trống TVALID ở S_AXIS | Scoreboard + cp_idle | test_backpressure | P1 | Chưa chạy |
| FLOW-03 | Luồng | Credit chặn S_AXIS khi FIFO gần đầy, FIFO không tràn | SVA a_fifo_no_overflow + c_in_stall + c_fifo_full | test_backpressure | P1 | Chưa chạy |
| FLOW-04 | Luồng | TDATA/TLAST giữ nguyên khi TVALID & !TREADY | SVA a_m_axis_hold + c_last_under_bp | Mọi test | P1 | Chưa chạy |
| FLOW-05 | Luồng | Nhiều khung liên tiếp, phát hiện kết thúc bằng polling | Scoreboard + STATUS | test_back2back | P2 | Chưa chạy |
| FLOW-06 | Luồng | TREADY chỉ lên khi BUSY, dừng sau đúng W×H pixel | SVA a_tready_only_busy + PIX_IN_CNT | Mọi test | P1 | Chưa chạy |
| ERR-01 | Lỗi cấu hình | W/H < 3, W > MAX_W: ERR_CFG = 1, BUSY = 0, TREADY = 0, không IRQ | Test | test_err_cfg | P1 | Chưa chạy |
| ERR-02 | Lỗi cấu hình | Pool với W hoặc H = 3 bị từ chối | Test | test_err_cfg | P2 | Chưa chạy |
| ERR-03 | Lỗi cấu hình | START hợp lệ kế tiếp xóa ERR_CFG và chạy đúng | Test + Scoreboard | test_err_cfg | P2 | Chưa chạy |
| ERR-04 | Lỗi TLAST | TLAST sớm 1 beat: ERR_TLAST = 1, dữ liệu vẫn đúng | Test + Scoreboard + cp_tlast | test_err_tlast | P1 | Chưa chạy |
| ERR-07 | Lỗi TLAST | Thiếu TLAST ở beat cuối: ERR_TLAST = 1, khung vẫn kết thúc theo IMG_SIZE, dữ liệu đúng; có/không pool, có backpressure | Test + Scoreboard + cp_tlast | test_err_tlast | P1 | Chưa chạy |
| ERR-05 | Bảo vệ | Ghi cấu hình khi BUSY: PSLVERR, giá trị không đổi | Test | test_busy_lock | P1 | Chưa chạy |
| ERR-06 | Bảo vệ | START lại khi BUSY bị từ chối | Test | test_busy_lock | P2 | Chưa chạy |
| IRQ-01 | Ngắt | IRQ_EN = 0: chân irq = 0 nhưng IRQ_STAT = 1 | Test | test_irq | P1 | Chưa chạy |
| IRQ-02 | Ngắt | Bật IRQ_EN khi đang có sự kiện thì irq lên (mức) | Test | test_irq | P2 | Chưa chạy |
| IRQ-03 | Ngắt | Ghi 1 vào IRQ_STAT hạ irq; ghi 0 không tác dụng | Test | Mọi test có khung, test_reg_rw | P1 | Chưa chạy |
| IRQ-04 | Điều khiển | done_pulse dài 1 chu kỳ, BUSY xuống sau DONE, lên sau START | SVA a_done_pulse, a_start_busy | Mọi test | P1 | Chưa chạy |
| ABT-01 | Abort | ABORT khi IDLE không có tác dụng, không PSLVERR; ABORT+START cùng lúc không khởi động khung | Test | test_abort, cnn_uvm_reg_test | P2 | Chưa chạy |
| ABT-02 | Abort | ABORT trước khi nhận pixel nào: BUSY = 0, ABORTED = 1, không DONE/IRQ | Test + cg_abort.PH_NO_INPUT | test_abort | P1 | Chưa chạy |
| ABT-03 | Abort | ABORT giữa lúc nhận ảnh, có/không backpressure: TREADY = 0, FIFO và pipeline được xóa | Test + SVA a_abort_idle, a_push_only_busy + c_abort_mid_input, c_abort_pipe_busy | test_abort, cnn_uvm_abort_test | P1 | Chưa chạy |
| ABT-04 | Abort | ABORT khi đã nhận hết ảnh và kết quả còn nằm trong FIFO (M_AXIS bị chặn): TVALID về 0 | Test + cg_abort.PH_ALL_INPUT + c_abort_fifo_busy | test_abort | P1 | Chưa chạy |
| ABT-05 | Abort | Khi BUSY, ghi CTRL có ABORT không đổi POOL_EN/IRQ_EN, START đi kèm bị bỏ qua | Test | test_abort | P2 | Chưa chạy |
| ABT-06 | Abort | Khung kế tiếp sau ABORT đúng từng pixel (không còn pixel cũ), START xóa ABORTED | Scoreboard + c_start_after_abort | test_abort, cnn_uvm_abort_test | P1 | Chưa chạy |
| RST-01 | Reset | Reset bất đồng bộ giữa khung (trước/giữa/sau khi nhận ảnh): mọi thanh ghi về giá trị reset, hai luồng im | Test + cg_abort.reset | test_reset_mid_frame | P1 | Chưa chạy |
| RST-02 | Reset | Khung đầu tiên sau reset giữa khung đúng từng pixel | Scoreboard | test_reset_mid_frame | P1 | Chưa chạy |
| PERF-01 | Hiệu năng | Không backpressure, không khoảng trống: S_AXIS nhận đúng 1 pixel/chu kỳ suốt khung | Test + SVA a_full_rate | test_throughput, mọi test | P1 | Chưa chạy |
| PERF-02 | Hiệu năng | Độ trễ cố định: pixel ra cuối cùng rời M_AXIS đúng 7 chu kỳ sau pixel vào cuối cùng | Test | test_throughput | P2 | Chưa chạy |
| UVM-01 | UVM | Mô hình RAL: uvm_reg_hw_reset_seq và uvm_reg_bit_bash_seq đạt | RAL | cnn_uvm_reg_test | P2 | Chưa chạy |
| UVM-02 | UVM | Môi trường UVM chạy khung ngẫu nhiên và abort với cùng golden model, 0 mismatch | Scoreboard | cnn_uvm_random_test, cnn_uvm_abort_test | P2 | Chưa chạy |
| CNT-01 | Bộ đếm | PIX_IN/PIX_OUT_CNT đúng khi xong và đọc được giữa khung | Test | Mọi test có khung, test_busy_lock | P2 | Chưa chạy |
| MISC-01 | Reset | Không X/Z trên đầu ra điều khiển sau reset | SVA a_no_x | Mọi test | P1 | Chưa chạy |
| MISC-02 | Hồi quy | Toàn bộ testlist × 10 seed, functional coverage 100% | Coverage | make regress SEEDS="1..10" | P1 | Chưa chạy |
| MISC-03 | Code coverage | Code coverage DUT (statement, branch, condition, expression, toggle) đóng hoặc có lý do miễn trừ | Coverage + cov_waivers.do | make cov_report | P1 | Chưa chạy |

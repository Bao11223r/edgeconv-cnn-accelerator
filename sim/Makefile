#------------------------------------------------------------------------------
# EdgeConv CNN accelerator - simulation makefile
#   make SIM=questa TEST=test_smoke SEED=1        (Questa / ModelSim SE)
#   make SIM=vcs    TEST=test_random SEED=7       (Synopsys VCS)
#   make SIM=xcelium TEST=test_pool               (Cadence Xcelium)
#   make SIM=xsim   TEST=test_smoke               (Vivado simulator)
#   make SIM=questa_fse TEST=test_smoke           (Questa Intel FPGA Starter: no randomize/covergroup license)
#   make regress SIM=questa SEEDS="1 2 3"         (all tests in testlist.txt, every seed)
#   make cov_report SIM=questa                    (merge UCDBs -> cov_summary.txt, cov_holes.txt, cov_html/)
#   make lint                                     (Verilator lint of the RTL)
#   make uvm_regress SIM=questa SEEDS="1 2"       (UVM environment in tb_uvm/)
#   make uvm_run SIM=questa UVM_TEST=cnn_uvm_random_test SEED=3
# QBIN=<dir>/ selects a specific Questa install, e.g.
#   make regress SIM=questa QBIN=/opt/questasim/bin/
#   make clean
# Extra plusargs: make TEST=test_random PLUSARGS="+NUM_FRAMES=200 +DUMP"
#------------------------------------------------------------------------------
SIM      ?= questa
TEST     ?= test_smoke
SEED     ?= 1
SEEDS    ?= $(SEED)
QBIN     ?=
UVM_TEST ?= cnn_uvm_smoke_test
UVM_TESTS ?= cnn_uvm_reg_test cnn_uvm_smoke_test cnn_uvm_random_test cnn_uvm_abort_test
PLUSARGS ?=
LOGDIR   ?= logs
DEFINES  ?=

.PHONY: all compile run regress cov_report lint clean uvm_compile uvm_run uvm_regress

all: compile run

# ------------------------------- Questa ---------------------------------------
ifeq ($(SIM),questa)
compile:
	$(QBIN)vlib work
	$(QBIN)vlog -sv -timescale 1ns/1ps $(DEFINES) +cover=bcesft -f filelist.f -l compile.log
run:
	@mkdir -p $(LOGDIR)/ucdb
	$(QBIN)vsim -c tb_top -coverage -sv_seed $(SEED) +TEST=$(TEST) $(PLUSARGS) \
	     -do "coverage save -onexit -testname $(TEST)_$(SEED) $(LOGDIR)/ucdb/$(TEST)_$(SEED).ucdb; run -all; quit -f" \
	     -l $(LOGDIR)/$(TEST)_$(SEED).log
uvm_compile:
	$(QBIN)vlib work_uvm
	$(QBIN)vlog -work work_uvm -sv -timescale 1ns/1ps $(DEFINES) +cover=bcesft -f filelist_uvm.f -l compile_uvm.log
uvm_run:
	@mkdir -p $(LOGDIR)/ucdb
	$(QBIN)vsim -c -lib work_uvm uvm_tb_top -coverage -sv_seed $(SEED) +UVM_TESTNAME=$(UVM_TEST) $(PLUSARGS) \
	     -do "coverage save -onexit -testname $(UVM_TEST)_$(SEED) $(LOGDIR)/ucdb/$(UVM_TEST)_$(SEED).ucdb; run -all; quit -f" \
	     -l $(LOGDIR)/$(UVM_TEST)_$(SEED).log
uvm_regress: uvm_compile
	@mkdir -p $(LOGDIR)
	@for s in $(SEEDS); do for t in $(UVM_TESTS); do \
	   $(MAKE) --no-print-directory uvm_run SIM=$(SIM) QBIN=$(QBIN) UVM_TEST=$$t SEED=$$s > /dev/null 2>&1; \
	   if grep -q "TEST PASSED" $(LOGDIR)/$${t}_$$s.log && ! grep -q "SVA\]" $(LOGDIR)/$${t}_$$s.log; \
	   then echo "PASS  $$t  seed=$$s"; else echo "FAIL  $$t  seed=$$s"; fi; \
	 done; done | tee $(LOGDIR)/uvm_regress_summary.txt
COV_UCDB ?= $(LOGDIR)/ucdb/*.ucdb
cov_report:
	$(QBIN)vcover merge -out $(LOGDIR)/merged.ucdb $(COV_UCDB) > /dev/null
	@if [ -f cov_waivers.do ]; then \
	   $(QBIN)vsim -c -viewcov $(LOGDIR)/merged.ucdb -do "do cov_waivers.do; coverage save $(LOGDIR)/merged.ucdb; quit -f" > $(LOGDIR)/cov_waivers.log; fi
	$(QBIN)vcover report -totals -recursive -instance /tb_top/dut -code bcefst $(LOGDIR)/merged.ucdb > cov_code_dut.txt
	$(QBIN)vcover report -details -zeros -recursive -instance /tb_top/dut -code bcefst $(LOGDIR)/merged.ucdb > cov_holes.txt
	$(QBIN)vcover report -details -cvg -directive $(LOGDIR)/merged.ucdb > cov_func.txt
	-$(QBIN)vcover report -html -htmldir cov_html -details $(LOGDIR)/merged.ucdb > /dev/null 2>&1
	@grep -E "^ +(Statements|Branches|Conditions|Expressions|Toggle Bins)|Total coverage" cov_code_dut.txt | head -6
	@grep -E "TOTAL (COVERGROUP|DIRECTIVE) COVERAGE" cov_func.txt
endif

# --------------------- Questa Intel FPGA Starter Edition ----------------------
ifeq ($(SIM),questa_fse)
compile:
	vlib work
	vlog -sv -timescale 1ns/1ps +define+NO_SVV+NO_COVERAGE $(DEFINES) -f filelist.f -l compile.log
run:
	@mkdir -p $(LOGDIR)
	vsim -c tb_top -sv_seed $(SEED) +TEST=$(TEST) $(PLUSARGS) -do "run -all; quit -f" \
	     -l $(LOGDIR)/$(TEST)_$(SEED).log
endif

# -------------------------------- VCS -----------------------------------------
ifeq ($(SIM),vcs)
compile:
	vcs -full64 -sverilog -timescale=1ns/1ps $(DEFINES) -f filelist.f \
	    -debug_access+all -cm line+cond+fsm+tgl+branch+assert -l compile.log
run:
	@mkdir -p $(LOGDIR)
	./simv +TEST=$(TEST) +ntb_random_seed=$(SEED) $(PLUSARGS) \
	       -cm line+cond+fsm+tgl+branch+assert -cm_name $(TEST)_$(SEED) \
	       -l $(LOGDIR)/$(TEST)_$(SEED).log
cov_report:
	urg -dir simv.vdb -format both -report cov_report
endif

# ------------------------------- Xcelium --------------------------------------
ifeq ($(SIM),xcelium)
compile:
	@echo "xrun compiles and runs in one step"
run:
	@mkdir -p $(LOGDIR)
	xrun -sv -timescale 1ns/1ps $(DEFINES) -f filelist.f -access +rwc \
	     -svseed $(SEED) +TEST=$(TEST) $(PLUSARGS) -l $(LOGDIR)/$(TEST)_$(SEED).log
endif

# ------------------------------ Vivado xsim -----------------------------------
ifeq ($(SIM),xsim)
compile:
	xvlog -sv -i ../tb/pkg -i ../tb/tests $(DEFINES) -f filelist_xsim.f -log compile.log
	xelab tb_top -s tb_snap -timescale 1ns/1ps -debug typical -log elab.log
run:
	@mkdir -p $(LOGDIR)
	xsim tb_snap -R -sv_seed $(SEED) -testplusarg TEST=$(TEST) \
	     $(foreach p,$(PLUSARGS),-testplusarg $(patsubst +%,%,$(p))) \
	     -log $(LOGDIR)/$(TEST)_$(SEED).log
endif

# ------------------------------ Regression ------------------------------------
regress: compile
	@mkdir -p $(LOGDIR)
	@for s in $(SEEDS); do \
	   grep -v '^#' testlist.txt | grep -v '^\s*$$' | while read t args; do \
	     $(MAKE) --no-print-directory run SIM=$(SIM) QBIN=$(QBIN) TEST=$$t SEED=$$s PLUSARGS="$$args" > /dev/null 2>&1; \
	     if grep -q "TEST PASSED" $(LOGDIR)/$${t}_$$s.log && ! grep -q "SVA\]" $(LOGDIR)/$${t}_$$s.log; \
	     then echo "PASS  $$t  seed=$$s"; \
	     else echo "FAIL  $$t  seed=$$s"; fi; \
	   done; \
	 done | tee $(LOGDIR)/regress_summary.txt
	@echo "passed: $$(grep -c ^PASS $(LOGDIR)/regress_summary.txt) / $$(wc -l < $(LOGDIR)/regress_summary.txt)"

# ------------------------------- Lint -----------------------------------------
RTL_FILES = ../rtl/cnn_acc_pkg.sv ../rtl/sync_fifo.sv ../rtl/apb_regfile.sv ../rtl/cnn_ctrl.sv \
            ../rtl/line_buffer_win.sv ../rtl/conv3x3_mac.sv ../rtl/relu_quant.sv \
            ../rtl/maxpool2x2.sv ../rtl/cnn_acc_top.sv
lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME --top-module cnn_acc_top $(RTL_FILES)

clean:
	rm -rf work work_uvm compile_uvm.log transcript *.wlf simv simv.daidir csrc ucli.key *.vdb \
	       xsim.dir *.jou *.pb xcelium.d xrun.* waves.vcd $(LOGDIR) cov_html cov_report \
	       compile.log elab.log cov_code_dut.txt cov_func.txt cov_holes.txt

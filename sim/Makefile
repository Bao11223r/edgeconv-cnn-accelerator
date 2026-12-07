#------------------------------------------------------------------------------
# EdgeConv CNN accelerator - simulation makefile
#   make SIM=questa TEST=test_smoke SEED=1        (Questa / ModelSim SE)
#   make SIM=vcs    TEST=test_random SEED=7       (Synopsys VCS)
#   make SIM=xcelium TEST=test_pool               (Cadence Xcelium)
#   make SIM=xsim   TEST=test_smoke               (Vivado simulator)
#   make SIM=questa_fse TEST=test_smoke           (Questa Intel FPGA Starter: no randomize/covergroup license)
#   make regress SIM=questa                       (all tests in testlist.txt)
#   make clean
# Extra plusargs: make TEST=test_random PLUSARGS="+NUM_FRAMES=200 +DUMP"
#------------------------------------------------------------------------------
SIM      ?= questa
TEST     ?= test_smoke
SEED     ?= 1
PLUSARGS ?=
LOGDIR   ?= logs
DEFINES  ?=

.PHONY: all compile run regress clean

all: compile run

# ------------------------------- Questa ---------------------------------------
ifeq ($(SIM),questa)
compile:
	vlib work
	vlog -sv -timescale 1ns/1ps $(DEFINES) +cover=bcesf -f filelist.f -l compile.log
run:
	@mkdir -p $(LOGDIR)
	vsim -c tb_top -coverage -sv_seed $(SEED) +TEST=$(TEST) $(PLUSARGS) \
	     -do "coverage save -onexit $(LOGDIR)/$(TEST)_$(SEED).ucdb; run -all; quit -f" \
	     -l $(LOGDIR)/$(TEST)_$(SEED).log
cov_report:
	vcover merge $(LOGDIR)/merged.ucdb $(LOGDIR)/*.ucdb
	vcover report -details -html -output cov_html $(LOGDIR)/merged.ucdb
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
	@grep -v '^#' testlist.txt | grep -v '^\s*$$' | while read t args; do \
	   $(MAKE) --no-print-directory run SIM=$(SIM) TEST=$$t SEED=$(SEED) PLUSARGS="$$args" > /dev/null 2>&1; \
	   if grep -q "TEST PASSED" $(LOGDIR)/$${t}_$(SEED).log; then echo "PASS  $$t"; \
	   else echo "FAIL  $$t"; fi; \
	 done | tee $(LOGDIR)/regress_summary.txt

clean:
	rm -rf work transcript *.wlf simv simv.daidir csrc ucli.key *.vdb \
	       xsim.dir *.jou *.pb xcelium.d xrun.* waves.vcd $(LOGDIR) cov_html cov_report \
	       compile.log elab.log

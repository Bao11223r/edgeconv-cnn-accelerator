@echo off
REM ---------------------------------------------------------------------------
REM  EdgeConv - run with Vivado xsim on Windows (open "Vivado Tcl/Cmd prompt"
REM  or run settings64.bat first so xvlog/xelab/xsim are on PATH)
REM  usage:  run_xsim.bat test_smoke 1
REM  Add NO_COVERAGE if your Vivado version rejects covergroups:
REM          run_xsim.bat test_smoke 1 NO_COVERAGE
REM ---------------------------------------------------------------------------
set TEST=%1
if "%TEST%"=="" set TEST=test_smoke
set SEED=%2
if "%SEED%"=="" set SEED=1
set DEF=
if "%3"=="NO_COVERAGE" set DEF=-d NO_COVERAGE

call xvlog -sv -i ../tb/pkg -i ../tb/tests %DEF% -f filelist_xsim.f -log compile.log || goto :err
call xelab tb_top -s tb_snap -timescale 1ns/1ps -debug typical -log elab.log || goto :err
if not exist logs mkdir logs
call xsim tb_snap -R -sv_seed %SEED% -testplusarg TEST=%TEST% -log logs\%TEST%_%SEED%.log
goto :eof
:err
echo *** compile/elaborate failed - see compile.log / elab.log ***

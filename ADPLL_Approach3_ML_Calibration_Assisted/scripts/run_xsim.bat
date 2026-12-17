@echo off
REM Command-line xsim flow on Windows. Open the "Vivado 2026.1 Tcl Shell" (or a cmd
REM window after running settings64.bat), cd to the project root, then e.g.:
REM    scripts\run_xsim.bat tb_all_metrics -testplusarg N=200
REM    scripts\run_xsim.bat tb_m5_pvt -testplusarg FULL=1
set TOP=%1
if "%TOP%"=="" set TOP=tb_all_metrics
shift
set ARGS=
:loop
if "%1"=="" goto done
set ARGS=%ARGS% %1
shift
goto loop
:done
if not exist xsim_run mkdir xsim_run
cd xsim_run
call xvlog ..\rtl\*.v ..\models\*.v ..\tb\adpll_bench.v ..\tb\pvt100_samples.v ..\tb\%TOP%.v || exit /b 1
call xelab -debug off %TOP% -s %TOP%_snap || exit /b 1
call xsim %TOP%_snap -R %ARGS% > %TOP%.log
type %TOP%.log
cd ..

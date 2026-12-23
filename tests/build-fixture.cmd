@echo off
call "%~1\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
cl /nologo /LD /Zi "%~dp0fixture.cpp" /link /debug:full /incremental:no /pdb:fixture.pdb

@echo off
call "%~1\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
cl /nologo /EHsc /std:c++17 /I"%~1\DIA SDK\include" "%~dp0resolve-symbols.cpp" /link /libpath:"%~1\DIA SDK\lib\amd64" diaguids.lib ole32.lib oleaut32.lib advapi32.lib

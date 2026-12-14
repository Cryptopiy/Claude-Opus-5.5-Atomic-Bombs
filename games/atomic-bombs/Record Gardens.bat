@echo off
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "STAMP="
for /f %%T in ('.\runtime\python.exe -I -B -c "import time;print(time.time_ns())"') do set "STAMP=%%T"
if not defined STAMP goto failed
if not exist "Recordings" mkdir "Recordings"
if not exist "Recordings" goto failed
echo Recording the Gardens master into Recordings\Gardens_V34_%STAMP% ...
call "Play v3.bat" --render-street "%CD%\Recordings\Gardens_V34_%STAMP%"
set "RET=%ERRORLEVEL%"
popd
endlocal & exit /b %RET%
:failed
echo Could not prepare Recordings. Extract the complete archive to a writable folder.
popd
endlocal & exit /b 1

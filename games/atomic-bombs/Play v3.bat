@echo off
rem Never bypass the renderer watchdog. Keep this folder together.
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "PY=%CD%\runtime\python.exe"
set "GODOT_CONSOLE=%CD%\AtomicBombs.console.exe"
set "GUARD=%CD%\tools\godot_run.py"
if not exist "%PY%" goto missing
if not exist "%GUARD%" goto missing
if not exist "%GODOT_CONSOLE%" goto missing
if not exist "%CD%\AtomicBombs.exe" goto missing
if /I "%~1"=="--verify" goto verify
if /I "%~1"=="--verify-cinema" goto cinema
if /I "%~1"=="--verify-streets" goto city
if /I "%~1"=="--verify-arch" goto arch
if /I "%~1"=="--verify-districts" goto survey
if /I "%~1"=="--render-street" goto passage
if /I "%~1"=="--verify-device" goto device
if /I "%~1"=="--verify-4k" goto test4k
if /I "%~1"=="--render-lamp" goto lamp
if /I "%~1"=="--render-roofs" goto roofs
"%PY%" -I -B "%GUARD%" --purpose "Atomic Bombs V3 Windows" --timeout 0 --cwd "%CD%" -- %*
goto done
:verify
if "%~2"=="" goto missing
if exist "%~f2.log" goto missing
if exist "%~f2" goto missing
mkdir "%~f2" || goto missing
"%PY%" -I -B "%GUARD%" --purpose "V3 package route" --log "%~f2.log" --timeout 600 --cwd "%CD%" -- --windowed --resolution 1280x720 --audio-driver Dummy -- --entry_test --trace_boot --out "%~f2"
goto done
:cinema
if "%~2"=="" goto missing
if exist "%~f2.log" goto missing
if exist "%~f2" goto missing
mkdir "%~f2" || goto missing
"%PY%" -I -B "%GUARD%" --purpose "V3 cinema route" --log "%~f2.log" --timeout 480 --cwd "%CD%" -- --windowed --resolution 1600x900 --audio-driver Dummy -- --entry_test --v3_qa route --quality high --out "%~f2"
goto done
:city
set "WALKCHECK=walkway"
goto checkcity
:arch
set "WALKCHECK=ordinary"
goto checkcity
:survey
set "WALKCHECK=districts"
goto checkcity
:passage
set "WALKCHECK=drive"
:checkcity
if "%~2"=="" goto missing
if exist "%~f2.log" goto missing
if exist "%~f2" goto missing
mkdir "%~f2" || goto missing
"%PY%" -I -B "%GUARD%" --purpose "V3 streets %WALKCHECK%" --log "%~f2.log" --timeout 600 --idle-log-timeout 150 --cwd "%CD%" -- --windowed --resolution 1920x1080 --audio-driver Dummy -- --entry_test --v3_qa %WALKCHECK% --quality high --out "%~f2"
goto done
:test4k
if "%~2"=="" goto missing
if exist "%~f2.log" goto missing
if exist "%~f2" goto missing
mkdir "%~f2" || goto missing
"%PY%" -I -B "%GUARD%" --purpose "V3 short 4K offline" --log "%~f2.log" --timeout 180 --cwd "%CD%" -- --windowed --resolution 1440x810 --audio-driver Dummy -- --entry_test --v3_qa short --quality high --out "%~f2"
goto done
:lamp
set "MONTAGE=full"
goto render
:roofs
set "MONTAGE=wide"
:render
if "%~2"=="" goto missing
if exist "%~f2.log" goto missing
if exist "%~f2" goto missing
mkdir "%~f2" || goto missing
"%PY%" -I -B "%GUARD%" --purpose "V3 master %MONTAGE%" --log "%~f2.log" --timeout 1800 --idle-log-timeout 150 --cwd "%CD%" -- --windowed --resolution 1440x810 --audio-driver Dummy -- --entry_test --v3_qa %MONTAGE% --quality high --out "%~f2"
goto done
:device
if "%~2"=="" goto missing
if exist "%~f2.log" goto missing
if exist "%~f2" goto missing
mkdir "%~f2" || goto missing
"%PY%" -I -B "%GUARD%" --purpose "V3 muted Windows route" --log "%~f2.log" --timeout 600 --cwd "%CD%" -- --windowed --resolution 1280x720 -- --entry_test --device_probe --trace_boot --out "%~f2"
goto done
:missing
echo Keep the complete Windows folder together. See HOW_TO_RUN_EN.md or HOW_TO_RUN_RU.md.
pause
popd
endlocal & exit /b 2
:done
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" if "%~1"=="" pause
popd
endlocal & exit /b %RC%

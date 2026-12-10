@echo off
setlocal enabledelayedexpansion
rem Builds every example. Examples with unit tests are built as tests and run.
rem Usage: scripts\laravel_helpers\build_all_examples.bat [compiler]

set "ROOT=%~dp0..\.."
set "COMPILER=%~1"
if "%COMPILER%"=="" set "COMPILER=ldc2"
set "BUILD=%TEMP%\laravel_d_examples"
if not exist "%BUILD%" mkdir "%BUILD%"
set "LIST=%BUILD%\files.rsp"
if exist "%LIST%" del "%LIST%"
for /r "%ROOT%\source" %%f in (*.d) do (
    set "p=%%f"
    echo "!p:\=/!">>"%LIST%"
)

set "FAILED=0"
for /r "%ROOT%\examples" %%f in (*.d) do (
    set "NAME=%%~nf"
    findstr /b /c:"unittest" "%%f" >nul
    if errorlevel 1 (
        "%COMPILER%" -I"%ROOT%\source" "%%f" "@%LIST%" -of="%BUILD%\!NAME!.exe" -od="%BUILD%"
    ) else (
        "%COMPILER%" -unittest -main -I"%ROOT%\source" "%%f" "@%LIST%" -of="%BUILD%\!NAME!.exe" -od="%BUILD%"
        if not errorlevel 1 "%BUILD%\!NAME!.exe"
    )
    if errorlevel 1 (
        echo FAILED: !NAME!
        set "FAILED=1"
    ) else (
        echo ok: !NAME!
    )
)
exit /b %FAILED%

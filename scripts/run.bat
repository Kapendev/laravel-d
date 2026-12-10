@echo off
setlocal enabledelayedexpansion
rem Builds and runs a single-file laravel-d program without DUB.
rem Usage: scripts\run.bat <file.d> [compiler] [-- program arguments]
rem Example: scripts\run.bat examples\basics\_001_hello.d ldc2

set "ROOT=%~dp0.."
set "FILE=%~1"
if "%FILE%"=="" (
    echo Usage: scripts\run.bat ^<file.d^> [compiler]
    exit /b 1
)
for %%i in ("%FILE%") do (
    set "NAME=%%~ni"
    set "FOLDER=%%~dpi"
)

set "COMPILER=ldc2"
shift
if not "%~1"=="" if not "%~1"=="--" (
    set "COMPILER=%~1"
    shift
)
if "%~1"=="--" shift
set "ARGS="
:collect
if "%~1"=="" goto build
set ARGS=!ARGS! %1
shift
goto collect

:build
set "BUILD=%TEMP%\laravel_d_build"
if not exist "%BUILD%" mkdir "%BUILD%"
set "LIST=%BUILD%\files.rsp"
if exist "%LIST%" del "%LIST%"
for /r "%ROOT%\source" %%f in (*.d) do (
    set "p=%%f"
    echo "!p:\=/!">>"%LIST%"
)

"%COMPILER%" -I"%ROOT%\source" -I"%FOLDER%" "%FILE%" "@%LIST%" -of="%BUILD%\%NAME%.exe" -od="%BUILD%"
if errorlevel 1 exit /b 1
"%BUILD%\%NAME%.exe" %ARGS%

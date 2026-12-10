@echo off
setlocal enabledelayedexpansion
rem Regenerates the list of files that `laravel-d:setup` embeds into its executable.
rem Run this after adding or removing a file in packages\setup\source\template.

pushd "%~dp0..\..\packages\setup\source\template"
set "BASE=%CD%\"
(for /r %%f in (*) do (
    set "p=%%f"
    set "p=!p:%BASE%=!"
    set "p=!p:\=/!"
    if not "!p!"=="manifest.txt" if not "!p!"=="manifest.tmp" echo !p!
)) | sort > manifest.tmp
move /y manifest.tmp manifest.txt >nul
popd
echo Wrote manifest.txt

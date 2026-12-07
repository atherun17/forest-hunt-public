@echo off
setlocal
pushd "%~dp0"
python serve_web.py
if errorlevel 1 pause
popd

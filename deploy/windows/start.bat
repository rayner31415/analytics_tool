@echo off

for %%I in ("%~dp0..\..") do set "ROOT_DIR=%%~fI"
set "LOG_DIR=%~dp0logs"
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"

set "PYTHON_EXE=%ROOT_DIR%\.venv\Scripts\python.exe"

cd /d "%ROOT_DIR%\core_django"
start /B "" "%PYTHON_EXE%" -m waitress --host=127.0.0.1 --port=8000 --threads=8 config.wsgi:application >> "%LOG_DIR%\django.log" 2>&1

cd /d "%ROOT_DIR%\analytics_fastapi\app"
"%PYTHON_EXE%" -m uvicorn main:app --host 127.0.0.1 --port 8001 --workers 1 >> "%LOG_DIR%\fastapi.log" 2>&1

@echo off
cd /d "%~dp0"
if not exist .venv\Scripts\python.exe (
  py -3 -m venv .venv || python -m venv .venv || exit /b 1
)
.venv\Scripts\python.exe -m pip install -r requirements.txt || exit /b 1
echo Open http://127.0.0.1:8000
.venv\Scripts\python.exe -m uvicorn backend.main:get_app --factory --host 127.0.0.1 --port 8000 --no-access-log

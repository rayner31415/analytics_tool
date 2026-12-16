#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PIDS=()

cleanup() {
  echo ""
  echo "Encerrando serviços..."
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
}
trap cleanup EXIT INT TERM

echo "1/3 Iniciando core_django (porta 8000)..."
(
  cd "$ROOT_DIR/core_django"
  python3 manage.py makemigrations accounts --noinput || true
  python3 manage.py migrate --noinput
  python3 manage.py seed_demo
  exec python3 manage.py runserver 0.0.0.0:8000
) &
PIDS+=($!)

echo "2/3 Iniciando analytics_fastapi (porta 8001)..."
(
  cd "$ROOT_DIR/analytics_fastapi/app"
  exec uvicorn main:app --host 127.0.0.1 --port 8001 --reload
) &
PIDS+=($!)

sleep 2

echo "3/3 Iniciando frontend Flutter Web..."
cd "$ROOT_DIR/frontend"
flutter run -d chrome 


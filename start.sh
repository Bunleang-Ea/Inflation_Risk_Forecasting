#!/usr/bin/env bash
# Start the Inflation Risk Forecasting stack.
#
#   ./start.sh              FastAPI (:8000)  + Streamlit (:8501 -> 8000)
#   ./start.sh django       Django  (:8001)  + Streamlit (:8502 -> 8001)
#   ./start.sh all          both pairs
#
# Logs go to .run/*.log, pids to .run/*.pid. Safe to re-run: a service whose
# port is already open is left alone.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$ROOT/.run"
PY="$ROOT/.venv/bin/python"
mkdir -p "$RUN"

port_open() { ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$1\$"; }

pid_on_port() { ss -ltnp 2>/dev/null | grep -E "[:.]$1 " | grep -oE 'pid=[0-9]+' | head -1 | cut -d= -f2; }

# start_service <name> <port> <health-url> <workdir> <cmd...>
start_service() {
  local name=$1 port=$2 health=$3 wd=$4; shift 4

  if port_open "$port"; then
    echo "  $name  already listening on :$port (pid $(pid_on_port "$port"))  -> skipped"
    pid_on_port "$port" > "$RUN/$name.pid"
    return 0
  fi

  ( cd "$wd" && setsid nohup "$@" > "$RUN/$name.log" 2>&1 & )

  for _ in $(seq 1 40); do
    if curl -fsS -m 2 -o /dev/null "$health" 2>/dev/null; then
      local pid; pid=$(pid_on_port "$port")
      echo "${pid:-?}" > "$RUN/$name.pid"
      echo "  $name  UP on :$port (pid ${pid:-?})  log: .run/$name.log"
      return 0
    fi
    sleep 0.5
  done

  echo "  $name  FAILED to become healthy on :$port - see .run/$name.log" >&2
  tail -5 "$RUN/$name.log" >&2 2>/dev/null
  return 1
}

start_fastapi_pair() {
  echo "FastAPI + Streamlit (docs: http://localhost:8000/docs , app: http://localhost:8501)"
  start_service fastapi 8000 http://127.0.0.1:8000/api/health "$ROOT" \
    "$ROOT/.venv/bin/uvicorn" backend_fastapi.main:app --host 127.0.0.1 --port 8000
  start_service streamlit 8501 http://127.0.0.1:8501/_stcore/health "$ROOT/frontend" \
    env API_URL=http://localhost:8000 "$ROOT/.venv/bin/streamlit" run app.py \
        --server.port 8501 --server.headless true
}

start_django_pair() {
  echo "Django + Streamlit (admin: http://localhost:8001/admin , app: http://localhost:8502)"
  start_service django 8001 http://127.0.0.1:8001/api/health "$ROOT" \
    "$ROOT/.venv/bin/python" backend_django/manage.py runserver 8001 --noreload
  start_service streamlit-django 8502 http://127.0.0.1:8502/_stcore/health "$ROOT/frontend" \
    env API_URL=http://localhost:8001 "$ROOT/.venv/bin/streamlit" run app.py \
        --server.port 8502 --server.headless true
}

case "${1:-fastapi}" in
  fastapi) start_fastapi_pair ;;
  django)  start_django_pair ;;
  all)     start_fastapi_pair; start_django_pair ;;
  *) echo "usage: $0 [fastapi|django|all]" >&2; exit 2 ;;
esac
echo "done."

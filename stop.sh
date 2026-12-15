#!/usr/bin/env bash
# Stop the Inflation Risk Forecasting stack.
#
#   ./stop.sh           stop FastAPI (:8000) + Streamlit (:8501)
#   ./stop.sh django    stop Django (:8001)  + Streamlit (:8502)
#   ./stop.sh all       stop everything
#
# Only processes listening on those ports are touched.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$ROOT/.run"

stop_port() {
  local port=$1
  local pids
  pids=$(ss -ltnp 2>/dev/null | grep -E "[:.]$port " | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u)
  if [ -z "$pids" ]; then
    echo "  :$port  already free"
    return 0
  fi
  for pid in $pids; do
    kill "$pid" 2>/dev/null && echo "  :$port  stopped (pid $pid)" || echo "  :$port  could not kill $pid"
  done
  for _ in $(seq 1 20); do
    ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$port\$" || return 0
    sleep 0.25
  done
  echo "  :$port  still listening - forcing" >&2
  for pid in $pids; do kill -9 "$pid" 2>/dev/null; done
}

case "${1:-fastapi}" in
  fastapi) stop_port 8501; stop_port 8000; rm -f "$RUN"/fastapi.pid "$RUN"/streamlit.pid ;;
  django)  stop_port 8502; stop_port 8001; rm -f "$RUN"/django.pid "$RUN"/streamlit-django.pid ;;
  all)     stop_port 8501; stop_port 8502; stop_port 8000; stop_port 8001; rm -f "$RUN"/*.pid ;;
  *) echo "usage: $0 [fastapi|django|all]" >&2; exit 2 ;;
esac
echo "done."

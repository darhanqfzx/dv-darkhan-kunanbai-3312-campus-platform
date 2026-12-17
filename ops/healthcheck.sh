#!/usr/bin/env bash
# Health check for the Parking permits platform: app liveness and readiness
# through the ingress, and optionally the MySQL server.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ops/healthcheck.sh [-u BASE_URL] [-m] [-t SECONDS] [-h]
  -u BASE_URL  app URL (default: $APP_URL or http://127.0.0.1:8000)
  -m           also check MySQL with mysqladmin ping ($MYSQL_DEFAULTS, default /root/.my.cnf)
  -t SECONDS   timeout per request (default 5)
Exit codes: 0 healthy, 1 unhealthy, 2 bad usage.
EOF
}

URL="${APP_URL:-http://127.0.0.1:8000}"
CHECK_DB=0; TIMEOUT=5
DEFAULTS="${MYSQL_DEFAULTS:-/root/.my.cnf}"

while getopts "u:mt:h" opt; do
  case "$opt" in
    u) URL="$OPTARG" ;;
    m) CHECK_DB=1 ;;
    t) TIMEOUT="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || { echo "error: timeout must be a number" >&2; exit 2; }

status=0
probe() { # $1 path
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -m "$TIMEOUT" "$URL$1" || true)
  if [[ "$code" == "200" ]]; then echo "OK   $1 ($code)"; else echo "FAIL $1 ($code)"; status=1; fi
}

probe /healthz
probe /readyz

if (( CHECK_DB )); then
  if mysqladmin --defaults-extra-file="$DEFAULTS" --connect-timeout="$TIMEOUT" ping >/dev/null 2>&1; then
    echo "OK   mysql ping"
  else
    echo "FAIL mysql ping"; status=1
  fi
fi

exit "$status"

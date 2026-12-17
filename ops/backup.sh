#!/usr/bin/env bash
# Logical backup of the Parking permits MySQL database to S3.
# Runs on the DB VM (systemd timer, variant backup_cron_utc "49 3 * * *").
# AWS access comes from the VM's instance profile: no keys on the VM.
# Old dumps are removed by the bucket lifecycle rule (backup_retention_days = 14).
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ops/backup.sh [-b BUCKET] [-d DATABASE] [-h]
  -b BUCKET    S3 bucket for dumps   (default: $BACKUP_BUCKET)
  -d DATABASE  database to dump      (default: $DB_NAME or "parking")
Credentials for mysqldump are read from $MYSQL_DEFAULTS (default /root/.my.cnf).
Exit codes: 0 ok, 1 dump or upload failed, 2 bad usage.
EOF
}

BUCKET="${BACKUP_BUCKET:-}"
DB="${DB_NAME:-parking}"
DEFAULTS="${MYSQL_DEFAULTS:-/root/.my.cnf}"
PREFIX="${BACKUP_PREFIX:-mysql}"

while getopts "b:d:h" opt; do
  case "$opt" in
    b) BUCKET="$OPTARG" ;;
    d) DB="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

[[ -n "$BUCKET" ]] || { echo "error: no bucket (set BACKUP_BUCKET or -b)" >&2; usage >&2; exit 2; }
[[ -r "$DEFAULTS" ]] || { echo "error: cannot read MySQL defaults file $DEFAULTS" >&2; exit 2; }
command -v mysqldump >/dev/null || { echo "error: mysqldump not found" >&2; exit 1; }
command -v aws >/dev/null || { echo "error: aws cli not found" >&2; exit 1; }

ts="$(date -u +%Y%m%dT%H%M%SZ)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
file="$tmp/${DB}-${ts}.sql.gz"
key="${PREFIX}/${DB}-${ts}.sql.gz"

log() { printf '{"ts":"%s","event":"backup","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$*"; }

log "dumping $DB"
if ! mysqldump --defaults-extra-file="$DEFAULTS" --single-transaction --routines --triggers \
     --set-gtid-purged=OFF --databases "$DB" | gzip -9 > "$file"; then
  log "dump failed"; exit 1
fi
size=$(stat -c %s "$file")
if (( size < 100 )); then log "dump too small ($size bytes)"; exit 1; fi

log "uploading s3://$BUCKET/$key ($size bytes)"
if ! aws s3 cp --only-show-errors --sse AES256 "$file" "s3://$BUCKET/$key"; then
  log "upload failed"; exit 1
fi
log "done s3://$BUCKET/$key"

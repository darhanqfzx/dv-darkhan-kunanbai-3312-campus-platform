#!/usr/bin/env bash
# Restore a MySQL dump from S3 (made by ops/backup.sh).
# By default restores the newest dump into the same database; use -t to restore
# into another database first (safe test restore) and compare.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ops/restore.sh [-b BUCKET] [-k KEY | -l] [-t TARGET_DB] [-y] [-h]
  -b BUCKET     S3 bucket with dumps           (default: $BACKUP_BUCKET)
  -k KEY        object key to restore, e.g. mysql/parking-20261218T034900Z.sql.gz
  -l            restore the latest dump (default)
  -t TARGET_DB  restore into this database instead of the original one
  -y            do not ask for confirmation
Exit codes: 0 ok, 1 download or import failed, 2 bad usage, 3 cancelled.
EOF
}

BUCKET="${BACKUP_BUCKET:-}"
PREFIX="${BACKUP_PREFIX:-mysql}"
DEFAULTS="${MYSQL_DEFAULTS:-/root/.my.cnf}"
KEY=""; TARGET=""; YES=0

while getopts "b:k:lt:yh" opt; do
  case "$opt" in
    b) BUCKET="$OPTARG" ;;
    k) KEY="$OPTARG" ;;
    l) KEY="" ;;
    t) TARGET="$OPTARG" ;;
    y) YES=1 ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

[[ -n "$BUCKET" ]] || { echo "error: no bucket (set BACKUP_BUCKET or -b)" >&2; usage >&2; exit 2; }
[[ -r "$DEFAULTS" ]] || { echo "error: cannot read MySQL defaults file $DEFAULTS" >&2; exit 2; }
if [[ -n "$TARGET" && ! "$TARGET" =~ ^[A-Za-z0-9_]+$ ]]; then echo "error: bad target name" >&2; exit 2; fi

if [[ -z "$KEY" ]]; then
  KEY=$(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix "$PREFIX/" \
        --query 'sort_by(Contents,&LastModified)[-1].Key' --output text)
  [[ -n "$KEY" && "$KEY" != "None" ]] || { echo "error: no dumps under s3://$BUCKET/$PREFIX/" >&2; exit 1; }
fi
src_db=$(basename "$KEY" | sed -E 's/-[0-9]{8}T[0-9]{6}Z\.sql\.gz$//')
dest="${TARGET:-$src_db}"

echo "restore s3://$BUCKET/$KEY -> database '$dest'"
if (( ! YES )); then
  read -r -p "type 'restore' to continue: " answer
  [[ "$answer" == "restore" ]] || { echo "cancelled"; exit 3; }
fi

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
aws s3 cp --only-show-errors "s3://$BUCKET/$KEY" "$tmp/dump.sql.gz" || { echo "error: download failed" >&2; exit 1; }

start=$(date +%s)
mysql --defaults-extra-file="$DEFAULTS" -e "CREATE DATABASE IF NOT EXISTS \`$dest\`"
# the dump contains "CREATE DATABASE / USE <src_db>"; rewrite them when restoring elsewhere
if ! gunzip -c "$tmp/dump.sql.gz" \
     | sed -E "s/^(CREATE DATABASE[^\`]*|USE )\`$src_db\`/\1\`$dest\`/" \
     | mysql --defaults-extra-file="$DEFAULTS" "$dest"; then
  echo "error: import failed" >&2; exit 1
fi
rows=$(mysql --defaults-extra-file="$DEFAULTS" -N -e "SELECT COUNT(*) FROM \`$dest\`.items" 2>/dev/null || echo "n/a")
echo "restored '$dest' in $(( $(date +%s) - start )) s; items rows: $rows"

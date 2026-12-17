#!/usr/bin/env bash
# Rotate the password of one MySQL user. Runs on the MySQL VM as root:
# generates a new password that meets the variant policy, sets it in MySQL,
# then stores it in SSM. Afterwards run ops/sync-secrets.sh on the k3s server
# so the new value reaches the pods (rolling restart).
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: ops/rotate-db-password.sh -u USER [-h]
  -u USER   app_rw or app_ro
Exit codes: 0 rotated, 1 MySQL or SSM failure, 2 bad usage.
USAGE
}

PREFIX="dv-darkhan-kunanbai-3312"
REGION="${AWS_REGION:-us-east-1}"
HOSTS="10.230.%"
DEFAULTS="${MYSQL_DEFAULTS:-/root/.my.cnf}"
USER_NAME=""
while getopts "u:h" opt; do
  case "$opt" in
    u) USER_NAME="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[[ "$USER_NAME" == "app_rw" || "$USER_NAME" == "app_ro" ]] || { usage >&2; exit 2; }

new="$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 20)-Rt8_"
# validate_password rejects the statement if the policy is not met
mysql --defaults-extra-file="$DEFAULTS" -e "ALTER USER '$USER_NAME'@'$HOSTS' IDENTIFIED BY '$new';"
umask 077; tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
printf '%s' "$new" > "$tmp"; unset new
aws ssm put-parameter --region "$REGION" --type SecureString --overwrite \
  --name "/$PREFIX/db/${USER_NAME}_password" --value "file://$tmp" >/dev/null
echo "rotated $USER_NAME at $(date -u +%FT%TZ); now run ops/sync-secrets.sh on the k3s server"

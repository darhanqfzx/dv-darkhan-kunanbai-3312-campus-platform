#!/usr/bin/env bash
# Installs monitoring and logging on the k3s server (idempotent: helm upgrade --install).
#   kube-prometheus-stack: Prometheus, Alertmanager, Grafana (/grafana), node-exporter, kube-state-metrics
#   fluent-bit: pod logs -> CloudWatch Logs /dv-darkhan-kunanbai-3312/pods
#   k8s/observability: ServiceMonitor for the app, alert rules, Grafana dashboard
# Secrets (Grafana admin, app_ro password for the MySQL datasource) come from SSM.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: ops/install-observability.sh [-d REPO_DIR] [-h]
  -d REPO_DIR  checkout of this repository (default: the directory above this script)
Exit codes: 0 installed, 1 helm/kubectl/AWS failure, 2 bad usage.
USAGE
}

PREFIX="dv-darkhan-kunanbai-3312"
REGION="${AWS_REGION:-us-east-1}"
DIR="$(cd "$(dirname "$0")/.." && pwd)"
while getopts "d:h" opt; do
  case "$opt" in
    d) DIR="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
MON="$PREFIX-monitoring"
LOG="$PREFIX-logging"

param() { aws ssm get-parameter --region "$REGION" --with-decryption --name "/$PREFIX/$1" --query Parameter.Value --output text; }

umask 077
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

graf=$(param grafana/admin_password)
if [[ "$graf" == "PLACEHOLDER" ]]; then
  python3 -c 'import secrets; print(secrets.token_urlsafe(18) + "-G7", end="")' > "$tmp/admin-password"
  aws ssm put-parameter --region "$REGION" --type SecureString --overwrite \
    --name "/$PREFIX/grafana/admin_password" --value "file://$tmp/admin-password" >/dev/null
else
  printf '%s' "$graf" > "$tmp/admin-password"
fi
param db/app_ro_password | tr -d '\n' > "$tmp/app-ro-password"
printf 'admin' > "$tmp/admin-user"
unset graf

for ns in "$MON" "$LOG"; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
done
kubectl -n "$MON" create secret generic "$PREFIX-grafana" \
  --from-file=admin-user="$tmp/admin-user" --from-file=admin-password="$tmp/admin-password" \
  --from-file=app-ro-password="$tmp/app-ro-password" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo add fluent https://fluent.github.io/helm-charts >/dev/null
helm repo update >/dev/null

helm upgrade --install "$PREFIX-kps" prometheus-community/kube-prometheus-stack \
  -n "$MON" -f "$DIR/k8s/observability/kube-prometheus-stack-values.yaml" --wait --timeout 10m
helm upgrade --install "$PREFIX-fluent-bit" fluent/fluent-bit \
  -n "$LOG" -f "$DIR/k8s/observability/fluent-bit-values.yaml" --wait --timeout 5m

kubectl create namespace "$PREFIX" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -k "$DIR/k8s/observability"

helm list -A
kubectl -n "$MON" get pods
kubectl -n "$LOG" get pods -o wide
echo "Grafana: http://<server-public-ip>/grafana  (user admin, password in SSM /$PREFIX/grafana/admin_password)"

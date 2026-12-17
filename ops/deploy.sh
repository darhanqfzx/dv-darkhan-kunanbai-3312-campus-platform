#!/usr/bin/env bash
# Deploy one image tag to the cluster. Runs on the k3s server; called by the
# CD workflow through SSM Run Command (or by hand). Rolls back automatically
# if the rollout does not become ready.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: ops/deploy.sh -t TAG [-s GIT_SHA] [-h]
  -t TAG      image tag to deploy: a git SHA (main) or vX.Y.Z (release)
  -s GIT_SHA  commit whose k8s/ manifests are applied (default: TAG)
Exit codes: 0 deployed, 1 rollout failed (rolled back), 2 bad usage.
USAGE
}

PREFIX="dv-darkhan-kunanbai-3312"
NS="$PREFIX"
REGION="${AWS_REGION:-us-east-1}"
REPO="https://github.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform.git"
TAG=""; SHA=""
while getopts "t:s:h" opt; do
  case "$opt" in
    t) TAG="$OPTARG" ;;
    s) SHA="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[[ -n "$TAG" ]] || { usage >&2; exit 2; }
[[ "$TAG" =~ ^(v[0-9]+\.[0-9]+\.[0-9]+|[0-9a-f]{7,40})$ ]] || { echo "error: tag must be a git SHA or vX.Y.Z, never latest" >&2; exit 2; }
SHA="${SHA:-$TAG}"
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
DEPLOY="$PREFIX-app"

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
git -C "$work" init -q
git -C "$work" fetch -q --depth 1 "$REPO" "$SHA"
git -C "$work" checkout -q FETCH_HEAD

ecr=$(aws ecr describe-repositories --region "$REGION" --repository-names "$PREFIX-app" --query 'repositories[0].repositoryUri' --output text)
bucket=$(aws s3api list-buckets --query "Buckets[?starts_with(Name, '$PREFIX-uploads-')].Name | [0]" --output text)

bash "$work/ops/sync-secrets.sh" -n "$NS" -r "$REGION"
/usr/local/bin/ecr-pull-secret.sh

kubectl -n "$NS" create configmap "$PREFIX-app-runtime" \
  --from-literal=BUCKET="$bucket" --from-literal=APP_VERSION="$TAG" --from-literal=GIT_SHA="$SHA" \
  --dry-run=client -o yaml | kubectl apply -f -

sed -i "s#newName: ECR_REPOSITORY.*#newName: $ecr#; s#newTag: GIT_SHA.*#newTag: \"$TAG\"#" "$work/k8s/app/kustomization.yaml"
kubectl apply -k "$work/k8s/app"
kubectl -n "$NS" annotate deploy "$DEPLOY" kubernetes.io/change-cause="deploy $TAG ($SHA)" --overwrite

if ! kubectl -n "$NS" rollout status deploy "$DEPLOY" --timeout=180s; then
  echo "rollout of $TAG failed: rolling back"
  kubectl -n "$NS" rollout undo deploy "$DEPLOY"
  kubectl -n "$NS" rollout status deploy "$DEPLOY" --timeout=180s || true
  exit 1
fi
kubectl -n "$NS" get deploy,pods -o wide
echo "deployed $TAG"

#!/bin/bash
# Create or delete an S3 bucket with the AWS CLI. Terraform calls it from terraform_data,
# because the Learner Lab service control policy denies s3:GetBucketObjectLockConfiguration,
# which the aws_s3_bucket resource always reads. All bucket settings stay in Terraform.
# Usage: s3-bucket.sh create <bucket> <name-tag> | destroy <bucket>
set -euo pipefail
ACTION=${1:?action}
BUCKET=${2:?bucket}
export AWS_DEFAULT_REGION=${AWS_DEFAULT_REGION:-us-east-1}

case "$ACTION" in
  create)
    NAME=${3:?name tag}
    if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
      echo "bucket $BUCKET already exists"
    else
      aws s3api create-bucket --bucket "$BUCKET" >/dev/null
      echo "bucket $BUCKET created"
    fi
    aws s3api put-bucket-tagging --bucket "$BUCKET" \
      --tagging "TagSet=[{Key=Name,Value=$NAME},{Key=Project,Value=dv-darkhan-kunanbai-3312}]"
    ;;
  destroy)
    if ! aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
      echo "bucket $BUCKET already gone"
      exit 0
    fi
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    # delete every object version and delete marker, 1000 at a time, then the bucket
    while :; do
      aws s3api list-object-versions --bucket "$BUCKET" --max-items 1000 --output json > "$TMP/v.json"
      N=$(python3 - "$TMP/v.json" "$TMP/del.json" <<'PY'
import json, sys
raw = open(sys.argv[1]).read().strip()
d = json.loads(raw) if raw else {}
objs = [{"Key": o["Key"], "VersionId": o["VersionId"]}
        for k in ("Versions", "DeleteMarkers") for o in (d.get(k) or [])][:1000]
json.dump({"Objects": objs, "Quiet": True}, open(sys.argv[2], "w"))
print(len(objs))
PY
)
      [ "$N" -gt 0 ] || break
      aws s3api delete-objects --bucket "$BUCKET" --delete "file://$TMP/del.json" >/dev/null
    done
    aws s3api delete-bucket --bucket "$BUCKET"
    echo "bucket $BUCKET deleted"
    ;;
  *) echo "unknown action $ACTION" >&2; exit 2 ;;
esac

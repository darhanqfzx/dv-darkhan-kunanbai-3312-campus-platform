# ADR 0002: Fluent Bit to CloudWatch Logs, 7-day retention

- Status: accepted (2026-12-17)
- Variant: `logging_stack = cloud-logging-fluentbit`

## Context
All pod logs must be searchable in one place, and one request must be
traceable by its `request_id`. The app already writes one JSON line per
request with a `request_id`.

## Decision
- Fluent Bit runs as a DaemonSet on both nodes (with a toleration for the
  control plane), tails `/var/log/containers/*.log` with the CRI parser,
  adds Kubernetes metadata, **merges the JSON log** into fields, and sends
  everything to the CloudWatch log group `/dv-darkhan-kunanbai-3312/pods`.
- Credentials come from the node's instance profile (IMDSv2, hop limit 2);
  no keys in the cluster.
- The log group is created by Terraform with **7 days retention**.
- Tracing query (Logs Insights):
  `fields @timestamp, kubernetes.pod_name, path, status, duration_ms | filter request_id = "<id>"`.

## Why 7 days
Long enough to investigate an incident from last week and to cover the time
between sessions, short enough to stay far inside the 5 GB CloudWatch free
tier with INFO-level logs. Older data has no value for a course project;
production would keep 30–90 days for audits.

## Alternatives considered
- **Loki + Alloy in the cluster**: free, but uses RAM on the 2 GB nodes and
  disappears with the cluster; not the variant.
- **CloudWatch agent**: AWS-native, but Fluent Bit is lighter and is what the
  variant asks for.

## Consequences
Logs survive a destroyed cluster until the next `terraform destroy` (which
deletes the log group). Request bodies are never logged.

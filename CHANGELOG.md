# Changelog

All notable changes to the Parking permits platform (variant
`dv-darkhan-kunanbai-3312`). Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.4.0] - 2026-12-18

### Fixed
Found during the first live AWS session:
- S3 buckets are created by `ops/s3-bucket.sh`, because the Learner Lab SCP denies the object lock read of `aws_s3_bucket` (#19).
- MySQL bootstrap waits for the instance role credentials and stops on an empty password (#20).
- MySQL bootstrap sets `HOME`, so the client reads `/root/.my.cnf` (#21).
- `mysqld_exporter` can read its config under `/etc/parking` (#22).

## [0.3.0] - 2026-12-17

### Added
- CD: every merge to `main` builds the image, pushes it to ECR tagged with the git SHA and deploys it (`deploy.yml`).
- Release: a `vX.Y.Z` tag creates a GitHub Release and deploys the semver image to the `prod` environment after approval (`release.yml`).
- Rollback in one workflow run (`rollback.yml`); `ops/deploy.sh` also rolls back by itself when a rollout fails.
- Monitoring: kube-prometheus-stack, Grafana RED dashboard JSON, alert rules for 5xx > 2 % and p95 > 700 ms, pod restarts, app and MySQL down, DB disk (#12).
- Logging: Fluent Bit ships all pod logs to CloudWatch Logs `/dv-darkhan-kunanbai-3312/pods`, 7-day retention (#12).

## [0.2.0] - 2026-12-17

### Added
- Terraform: VPC `10.230.0.0/16`, public/private/db subnets, security groups, k3s server and agent VMs (`k3s-2-nodes`), MySQL 8.4 VM, ECR, S3 buckets with lifecycle, SSM placeholders, log group (#8).
- Kubernetes manifests: Deployment (2 replicas, probes, limits), Service, Traefik Ingress, HPA at 70 % CPU, PDB; secrets synced from SSM; deploy and rotation scripts (#10).

### Fixed
- IaC gate findings: explicit S3 public access blocks, egress limited to 80/443 and the VPC (#8); password policy env moved out of the ConfigMap (#10).

## [0.1.0] - 2026-12-17

### Added
- Variant applied: theme Parking permits, password policy minimum 12 characters with a symbol (#2).
- CI security gates: gitleaks, Trivy image scan, pip-audit, IaC scan, password-policy job (#4).
- Ops scripts: `ops/backup.sh`, `ops/restore.sh`, `ops/healthcheck.sh` and a troubleshooting guide (#6).

[Unreleased]: https://github.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform/releases/tag/v0.1.0

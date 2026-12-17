# ADR 0003: secrets in SSM Parameter Store, delivered by a sync step

- Status: accepted (2026-12-17)

## Context
DB passwords, the app's `SECRET_KEY`, the k3s join token and the Grafana
admin password must live in a cloud secret manager, reach the pods, never be
in git, images, Terraform state or CI logs, and be rotatable.

## Decision
- **Store:** SSM Parameter Store `SecureString` parameters under
  `/dv-darkhan-kunanbai-3312/…` (standard tier: no charge). Terraform creates
  them with the value `PLACEHOLDER` and `ignore_changes = [value]`, so real
  values never enter the state.
- **Generate:** the MySQL VM generates the DB passwords at boot (policy:
  ≥ 12 characters with upper, lower, digit and symbol) and writes them to SSM;
  the k3s server generates the join token; `ops/sync-secrets.sh` generates
  `SECRET_KEY` once.
- **Deliver:** `ops/sync-secrets.sh` (run by every deploy) reads SSM with the
  instance role and creates the Kubernetes Secret `dv-…-app-secrets`. Pods
  mount it as files and read `DB_PASSWORD_FILE` / `SECRET_KEY_FILE`.
- **Rotate:** `ops/rotate-db-password.sh -u app_rw` on the DB VM sets a new
  password in MySQL and SSM; `ops/sync-secrets.sh` sees a new checksum and does
  a rolling restart, so the app keeps answering.

## CI credentials (Learner Lab limitation)
GitHub OIDC needs an IAM role trusted by GitHub, which Learner Lab cannot
create. A self-hosted runner on the server would use the instance role but
needs a long-lived registration and runs untrusted PR code on the cluster
node. Chosen: the **short-lived session credentials** of the lab (about 4 h)
are put in repository secrets at the start of a session and deleted at the
end; deploys are gated by `vars.DEPLOY_ENABLED`. In a normal AWS account this
would be an OIDC role with `sts:AssumeRoleWithWebIdentity`.

## Alternatives considered
- **External Secrets Operator**: more automatic, but one more controller on a
  2 GB node; the sync step is a 60-line script that is easy to explain.
- **Secrets Manager**: native rotation, but $0.40 per secret per month.

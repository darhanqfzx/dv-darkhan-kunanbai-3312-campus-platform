# ADR 0004: nightly MySQL dumps to S3, 14-day lifecycle; SSE-S3; local state

- Status: accepted (2026-12-17)
- Variant: `backup_cron_utc = 49 3 * * *`, `backup_retention_days = 14`

## Decision
- `ops/backup.sh` runs on the MySQL VM from a **systemd timer** with
  `OnCalendar=*-*-* 03:49:00 UTC` (`Persistent=true`, so a missed run happens
  at the next boot). It makes a consistent `mysqldump --single-transaction`,
  gzips it and uploads it to `s3://dv-…-backups-…/mysql/` with the instance role.
- The bucket has an S3 lifecycle rule that **expires dumps after 14 days**,
  versioning, public access blocked and default encryption.
- `ops/restore.sh` restores the latest (or a given) dump, also into a test
  database (`-t`) to verify a backup without touching live data.

## Encryption: SSE-S3 instead of a KMS key
Trivy rule AWS-0132 asks for a customer managed KMS key. The data is a course
project with no compliance requirement; SSE-S3 (AES-256) already encrypts at
rest, and a CMK adds $1/month and key policy work. Accepted in `.trivyignore`.

## Terraform state
Local state, gitignored (`*.tfstate`, `*.tfvars`), because the Learner Lab
account is created and destroyed often and a state bucket would have to exist
before the stack. The state holds no secret values (placeholders only). In a
long-lived account the state would go to an S3 backend with versioning and
locking.

## Alternatives considered
- **Kubernetes CronJob** for backups: the DB is not in the cluster, so a timer
  on the DB VM has fewer moving parts and works while the cluster is down.
- **EBS snapshots (DLM)**: fast restore of the whole disk, but Learner Lab
  cannot create the DLM role; dumps are portable and testable.

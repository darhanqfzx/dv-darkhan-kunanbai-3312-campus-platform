# Parking permits — dv-darkhan-kunanbai-3312 campus platform

CSS4003 DevOps 2 final project (Narxoz University), Darkhan Kunanbai (s23068152).
A FastAPI service that stores **parking permits** (title = plate / permit holder,
description = zone and validity), deployed and operated on AWS (Learner Lab,
`us-east-1`) with Terraform, k3s, a self-hosted MySQL, CI/CD, monitoring and logging.

## My variant

| Field | Value | Where it is applied |
|---|---|---|
| theme | Parking permits | `APP_NAME`, this README |
| resource_prefix | `dv-darkhan-kunanbai-3312` | every AWS and Kubernetes resource name |
| vpc_cidr | `10.230.0.0/16` | [`network.tf`](infra/terraform/network.tf) |
| db_engine | mysql (self-hosted) | DB VM in the private subnet |
| clickhouse_required | no | `CLICKHOUSE_URL` stays unset |
| cluster | k3s-2-nodes | one k3s server + one agent VM |
| logging_stack | cloud-logging-fluentbit | Fluent Bit -> CloudWatch Logs |
| password_min_length | 12 | MySQL `validate_password`, [`app/security.py`](app/security.py), [`scripts/check-password-policy.sh`](scripts/check-password-policy.sh) |
| password_require_symbol | yes | same three places |
| hpa_cpu_target | 70 % | [`k8s/app/hpa.yaml`](k8s/app/hpa.yaml) |
| alert_error_rate_pct | 2 % | [`k8s/observability/alert-rules.yaml`](k8s/observability/alert-rules.yaml) |
| alert_p95_ms | 700 ms | [`k8s/observability/alert-rules.yaml`](k8s/observability/alert-rules.yaml) |
| backup_cron_utc | `49 3 * * *` | systemd timer on the MySQL VM ([`variables.tf`](infra/terraform/variables.tf), [`mysql.sh.tftpl`](infra/terraform/templates/mysql.sh.tftpl)) |
| backup_retention_days | 14 | S3 lifecycle rule ([`storage.tf`](infra/terraform/storage.tf)) |

## Architecture

```mermaid
flowchart LR
  user((Users)) -->|HTTP 80| ing
  dev((Developer)) -->|PR / tag| gh[GitHub Actions<br/>CI gates, CD, release, rollback]
  subgraph aws[AWS us-east-1 · VPC 10.230.0.0/16]
    subgraph pub[Public subnet 10.230.0.0/24]
      subgraph srv[VM dv-…-k3s-server · t3.medium]
        ing[Traefik ingress]
        mon[Prometheus · Grafana<br/>Alertmanager]
        app1[app pod]
      end
      nat[NAT gateway]
    end
    subgraph priv[Private subnet 10.230.11.0/24]
      subgraph agt[VM dv-…-k3s-agent · t3.small]
        app2[app pod]
        fb[Fluent Bit DaemonSet]
      end
    end
    subgraph dbs[DB subnet 10.230.20.0/24 · no inbound from internet]
      db[(VM dv-…-mysql<br/>MySQL 8.4<br/>exporters · backup timer)]
    end
  end
  ing --> app1 & app2
  app1 & app2 -->|3306 app_rw| db
  mon -->|9100 / 9104| db
  app1 & app2 -->|attachments| s3u[(S3 uploads)]
  db -->|nightly 03:49 UTC dump| s3b[(S3 backups<br/>14-day lifecycle)]
  fb --> cw[CloudWatch Logs<br/>7 days]
  ssm[SSM Parameter Store<br/>SecureString] -.->|sync step| srv
  gh -->|push SHA / semver| ecr[(ECR)]
  gh -->|SSM Run Command: ops/deploy.sh| srv
  ecr --> app1 & app2
  agt -.->|outbound only| nat
```

- **Public:** only the k3s server's ports 80/443 (Traefik). The k3s API (6443) is open to the admin IP only; there is **no SSH** (SSM Session Manager).
- **Private:** the k3s agent and the MySQL VM have no public IP; MySQL accepts 3306 only from the two node security groups.
- **No keys on VMs or pods:** everything uses `LabInstanceProfile` (IMDSv2; hop limit 2 so pods can use it for S3 and CloudWatch).
- Decisions: [docs/adr](docs/adr) · cost and teardown: [docs/cost.md](docs/cost.md).

## Repository layout

| Path | What |
|---|---|
| `app/`, `tests/`, `Dockerfile` | the given FastAPI service (variant: theme, password policy) |
| `infra/terraform/` | VPC, subnets, security groups, NACL, 3 VMs with bootstrap, ECR, S3, SSM placeholders, log group |
| `k8s/app/` | Kustomize: Deployment, Service, Ingress, HPA, PDB, ConfigMap |
| `k8s/observability/` | Helm values (kube-prometheus-stack, Fluent Bit), ServiceMonitor, alert rules, Grafana dashboard JSON |
| `ops/` | backup, restore, health check, deploy, secret sync, password rotation, observability install |
| `.github/workflows/` | `ci` (gates), `deploy` (main), `release` (tags, prod approval), `rollback` |
| `docs/adr/` | architecture decision records |

## Deploy from zero

Prerequisites: AWS CLI v2, Terraform ≥ 1.6, an active Learner Lab session (credentials from *AWS Details* in `~/.aws/credentials`).

```bash
# 1. infrastructure (about 3 minutes; the VMs bootstrap themselves for ~5 more)
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars        # set admin_cidr to your IP/32
terraform init
terraform apply
terraform output                                     # app_url, instance_ids, ecr_repository_url ...

# 2. CI/CD access for this session (short-lived Learner Lab credentials, see ADR 0003)
gh secret set AWS_ACCESS_KEY_ID; gh secret set AWS_SECRET_ACCESS_KEY; gh secret set AWS_SESSION_TOKEN
gh variable set DEPLOY_ENABLED --body true

# 3. first deploy: Actions -> deploy -> Run workflow (main). It builds, pushes <git SHA> to ECR,
#    runs ops/deploy.sh on the server through SSM and smoke-tests http://<server-ip>/readyz

# 4. monitoring + logging (once per stack), in an SSM session on the k3s server:
sudo -i
git clone https://github.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform.git /opt/platform
/opt/platform/ops/install-observability.sh        # Grafana: http://<server-ip>/grafana
```

Release to prod: update `CHANGELOG.md`, then `git tag -a vX.Y.Z -m … && git push origin vX.Y.Z`; the `release` workflow creates the GitHub Release and waits for approval in the `prod` environment.

## Roll back

- **One workflow run:** Actions → **rollback** → tag = the previous version (`v0.3.0` or a git SHA) → environment.
- **Automatic:** `ops/deploy.sh` runs `kubectl rollout undo` when a new rollout does not become ready in 180 s.
- **By hand on the server:** `kubectl -n dv-darkhan-kunanbai-3312 rollout undo deploy/dv-darkhan-kunanbai-3312-app`.

## Teardown

```bash
cd infra/terraform && terraform destroy               # VMs, NAT, buckets (force_destroy), ECR, SSM, logs
gh variable set DEPLOY_ENABLED --body false
gh secret delete AWS_ACCESS_KEY_ID; gh secret delete AWS_SECRET_ACCESS_KEY; gh secret delete AWS_SESSION_TOKEN
aws ec2 describe-instances --filters Name=tag:Project,Values=dv-darkhan-kunanbai-3312 \
  --query 'Reservations[].Instances[].State.Name'      # expect [] or terminated
```

## Links

- Demo video: *(added after recording)*
- Grafana dashboard JSON: [`k8s/observability/dashboards/parking-red.json`](k8s/observability/dashboards/parking-red.json)
- Releases and changelog: [Releases](../../releases) · [CHANGELOG.md](CHANGELOG.md)

## Operations

| Script | What it does |
|---|---|
| `ops/backup.sh` | `mysqldump` of the `parking` database, gzip, upload to the backup bucket (instance role, no keys). Scheduled on the DB VM by a systemd timer at `49 3 * * *` UTC; the bucket lifecycle deletes dumps after 14 days. |
| `ops/restore.sh` | Restores the newest (or a given) dump from S3, into the same database or into a test database (`-t`). |
| `ops/healthcheck.sh` | Checks `/healthz` and `/readyz` through the ingress and, with `-m`, MySQL. Exit 1 when anything fails. |

All scripts use `set -euo pipefail`, print usage with `-h`, and return non-zero exit codes on failure (2 = bad usage).

### Troubleshooting: the app is down

```bash
ops/healthcheck.sh -u http://<ingress-host>          # which probe fails?
kubectl -n dv-darkhan-kunanbai-3312 get pods -o wide # CrashLoopBackOff? Pending? on which node?
kubectl -n dv-darkhan-kunanbai-3312 describe pod <pod>   # events: probes, image pull, scheduling
kubectl -n dv-darkhan-kunanbai-3312 logs deploy/dv-darkhan-kunanbai-3312-app --tail=50   # JSON logs, look at request_id / exc
kubectl -n dv-darkhan-kunanbai-3312 rollout undo deploy/dv-darkhan-kunanbai-3312-app     # bad release -> previous ReplicaSet
kubectl get nodes; sudo journalctl -u k3s -n 100     # node NotReady? k3s service on the server
# on the DB VM (SSM Session Manager, no SSH):
sudo systemctl status mysqld; sudo ss -tlnp | grep 3306; sudo ops/healthcheck.sh -m
sudo journalctl -u parking-backup.service -n 50      # did the nightly backup run?
curl -s http://<ingress-host>/readyz                 # {"checks":{"db":false}} -> DB or network (security group)
```

---

## Template documentation

### campus-app (template)

> **CSS4003 DevOps 2 — Final Project template (Narxoz University).** Click **“Use this template”** to create your own public repo.
> Assignment: [final-project.pdf](https://weeebdev-edu.github.io/css4003/pdfs/final-project.pdf) · Rubric: [final-project-rubric.pdf](https://weeebdev-edu.github.io/css4003/pdfs/final-project-rubric.pdf) · Report template: [final-project-report-template.pdf](https://weeebdev-edu.github.io/css4003/pdfs/final-project-report-template.pdf) · Free tier guide: [free-tier-guide.pdf](https://weeebdev-edu.github.io/css4003/pdfs/free-tier-guide.pdf)


A small, production-shaped web service that you **deploy and operate** for your
final project. The app is done for you, already observable and configurable.
Your job is everything around it: infrastructure, containers, orchestration,
CI/CD, secrets, monitoring, logging, security and the database.

Click **Use this template** to create your own repository (public, so it works
as a portfolio). Read your course's final-project assignment for the exact
requirements and your personal variant.

## What the app does

- Stores **items** (title, description) in a relational database:
  **PostgreSQL** or **MySQL**.
- Stores **attachments** in object storage: a local folder, **Amazon S3** or
  **Google Cloud Storage**.
- Optionally records every write as an event in **ClickHouse** (analytics).
- Exposes **health checks**, **Prometheus metrics** and **JSON logs**.
- Has a **password policy checker** you can use in your security checks.

## Run it locally (5 minutes)

You need Docker with Compose.

```bash
cp .env.example .env            # edit the values; never commit .env
docker compose up --build       # app + PostgreSQL
curl localhost:8000/readyz      # {"ready":true,...}
curl -X POST localhost:8000/api/items -H 'content-type: application/json' -d '{"title":"hello"}'
```

Other local setups:

```bash
# MySQL instead of PostgreSQL: switch DB_URL in .env to the mysql line, then
docker compose --profile mysql up --build
# ClickHouse analytics: uncomment CLICKHOUSE_URL in .env, then
docker compose --profile clickhouse up --build
# Prometheus (:9090) + Grafana (:3000, admin / GRAFANA_ADMIN_PASSWORD) with a ready dashboard
docker compose --profile monitoring up --build
# Port already taken on your machine? APP_PORT=8080 GRAFANA_PORT=3300 docker compose ...
```

Run the tests and the linter without Docker:

```bash
make venv && make test && make lint
```

## Configuration (environment variables)

Every setting is an environment variable. **Any secret can instead be read from
a file**: set `NAME_FILE=/path/to/file` (this is how Kubernetes and Docker
secrets are mounted).

| Variable | Required | Example / default | Meaning |
|---|---|---|---|
| `SECRET_KEY` | **yes** | 48 random chars | App secret. The app refuses to start if it's missing or shorter than 32 characters. |
| `DB_URL` | **yes** | `postgresql+psycopg://app_rw:${DB_PASSWORD}@db:5432/campus` | Database. Use `mysql+pymysql://...` for MySQL. |
| `DB_PASSWORD` | if `DB_URL` has `${DB_PASSWORD}` | from your secret manager | Filled into `DB_URL` and URL-encoded by the app. |
| `CLICKHOUSE_URL` | no | `clickhouse://analytics:PW@clickhouse:8123/campus` | Enables the ClickHouse events table. |
| `STORAGE_BACKEND` | no | `local` · `s3` · `gcs` | Where attachments go. |
| `BUCKET` | for s3/gcs | `ivanov-230103-files` | Bucket name (or a folder for `local`). |
| `APP_NAME` | no | `campus-app` | Shown on the home page. |
| `APP_OWNER` | no | `Ivanov Ivan (230103001)` | **Put your name and ID here.** Shown on `/` and `/info`. |
| `APP_VERSION`, `GIT_SHA` | no | set by your CI | Shown on `/info`; useful to prove which release is running. |
| `LOG_LEVEL`, `LOG_FORMAT` | no | `INFO`, `json` | Logging. Keep JSON in production. |
| `PASSWORD_MIN_LENGTH` | no | `12` | Used by the password checker. |

Cloud credentials are **not** configured here. boto3 (AWS) and
google-cloud-storage (GCP) use their default credential chains: an instance
role or service account in the cloud, `AWS_ENDPOINT_URL` for local emulators.
Never put access keys in the image, the repo or `.env` files you commit.

## Endpoints

| Method & path | What it does |
|---|---|
| `GET /` | HTML page with app name, owner, version and the host that served it |
| `GET /info` | JSON: version, git sha, hostname, db engine, storage backend |
| `GET /healthz` | Liveness: the process is up (no dependencies checked) |
| `GET /readyz` | Readiness: database and storage reachable, else **503** |
| `GET /metrics` | Prometheus: `http_requests_total`, `http_request_duration_seconds`, `items_total`, `db_up` |
| `GET/POST /api/items` | List (with `limit`, `offset`) / create items |
| `GET/PUT/DELETE /api/items/{id}` | Read / update / delete one item |
| `POST/GET /api/items/{id}/attachment` | Upload / download a file (multipart field `file`, max 10 MB) |
| `POST /api/admin/check-password` | `{"password": "..."}` → which policy rules pass |

Interactive API docs: `http://localhost:8000/docs`.

## What's in the repo

```
app/                 the service (FastAPI, SQLAlchemy, prometheus-client)
app/sql/             EXAMPLE least-privilege roles for PostgreSQL / MySQL, ClickHouse DDL
tests/               pytest suite (uses SQLite, no services needed)
Dockerfile           multi-stage, non-root, with HEALTHCHECK
compose.yaml         LOCAL development only
deploy/local/        Prometheus + Grafana config for the local monitoring profile
.github/workflows/   ci.yml: lint + tests only
```

## What is deliberately left for you

The template stops at "runs on my laptop". Your project adds, depending on your
course and variant:

- **Infrastructure as code** (Terraform) for your cloud: AWS **or** GCP.
- **Networking**: your own VPC, subnets and firewall rules; the database is
  never reachable from the internet.
- **Orchestration**: Kubernetes manifests or a Helm chart (Deployment,
  Service, Ingress, probes using `/healthz` and `/readyz`, resource limits,
  autoscaling), or the platform your variant requires.
- **Database**: your own PostgreSQL / MySQL (and ClickHouse if your variant
  has it) with separate roles (`admin`, `app_rw`, `app_ro`), a password policy
  and backups. Start from `app/sql/`, then harden it.
- **Secrets**: a cloud secret manager (AWS Secrets Manager / SSM Parameter
  Store, or GCP Secret Manager), delivered to the app as env vars or files.
- **CI/CD**: extend `ci.yml` with image build, security checks (secret scan,
  image scan, dependency audit, password policy), push to a registry, deploy
  and rollback.
- **Monitoring and logging**: scrape `/metrics`, dashboards, alert rules,
  central collection of the JSON logs.

Keep the app code mostly as it is: you're graded on how you build, ship, secure
and run it, not on new features.

# Cost estimate and teardown

Region `us-east-1`, on-demand prices (AWS pricing pages, checked 2026-12-17).
Pricing Calculator estimate link: *(added after the session)*.

| Resource | Size | $/hour | $/month if left on (730 h) |
|---|---|---|---|
| k3s server | t3.medium | 0.0416 | 30.37 |
| k3s agent | t3.small | 0.0208 | 15.18 |
| MySQL VM | t3.small | 0.0208 | 15.18 |
| NAT gateway | 1 | 0.045 + 0.045/GB | 32.85 + traffic |
| Public IPv4 | 2 (server, NAT) | 0.010 | 7.30 |
| EBS gp3 | 70 GB | – | 5.60 |
| S3, ECR, CloudWatch Logs, SSM standard | small | – | < 1 |
| **Total** | | **≈ 0.14/h** | **≈ 107** |

## How the cost is kept low
- The stack exists only during work sessions: `terraform apply`, evidence,
  `terraform destroy`. A 2-hour session costs about **$0.30**.
- One NAT gateway (not one per AZ), an S3 gateway endpoint (free) so backups
  and attachments do not pass through the NAT.
- No load balancer: Traefik on the server's public IP.
- No EKS, no managed DB, no Secrets Manager (SSM standard parameters are free).
- Short retention: logs 7 days, Prometheus 3 days, ECR keeps 20 images.

## Teardown record
| Date (UTC) | What | Proof |
|---|---|---|
| *(session date)* | `terraform destroy` | output in the report |

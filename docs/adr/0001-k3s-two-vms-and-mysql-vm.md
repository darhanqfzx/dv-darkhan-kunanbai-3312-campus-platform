# ADR 0001: k3s on two EC2 VMs, MySQL on its own private VM

- Status: accepted (2026-12-17)
- Variant: `cluster = k3s-2-nodes`, `db_engine = mysql` (self-hosted)

## Context
The platform needs a real multi-node Kubernetes cluster (node-failure drill), a
self-hosted MySQL with roles and backups, and it must fit in an AWS Academy
Learner Lab budget shared with another course. Learner Lab cannot create IAM
roles, and EKS costs $0.10/h for the control plane alone.

## Decision
- k3s on two VMs built by Terraform user data: a **server** (`t3.medium`, public
  subnet, Traefik ingress, Prometheus/Grafana) and an **agent** (`t3.small`,
  private subnet). The server is schedulable, so the app keeps running on it
  when the agent is drained.
- MySQL 8.4 runs on a **separate VM** in the DB subnet, not in Kubernetes.
- Nodes are labelled with `topology.kubernetes.io/zone`; the server is in
  us-east-1a, the agent in us-east-1b.

## Alternatives considered
- **EKS**: managed control plane, but $0.10/h, managed node groups need IAM
  roles that Learner Lab cannot create.
- **k3s single node**: cheaper, but no node-failure drill.
- **MySQL as a StatefulSet + PVC**: one VM fewer, but the database would share
  memory with the app and Prometheus on a 2 GB node, and the local-path PVC
  is bound to one node, so draining that node stops the DB anyway. A VM keeps
  the DB isolated and its backups independent of the cluster.

## Consequences
- The k3s server is a single point of failure for the control plane and the
  ingress (documented; HA would need three servers and a load balancer).
- The DB VM needs its own exporters (node_exporter, mysqld_exporter) and is
  scraped by Prometheus as static targets.

variable "prefix" {
  description = "Variant resource_prefix; starts every resource name."
  type        = string
  default     = "dv-darkhan-kunanbai-3312"
}

variable "region" {
  description = "AWS region (Learner Lab allows us-east-1)."
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "Variant vpc_cidr."
  type        = string
  default     = "10.230.0.0/16"
}

variable "azs" {
  description = "Two availability zones: [a, b]."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "admin_cidr" {
  description = "Your public IP as x.x.x.x/32. Only used for the k3s API (6443) and Grafana port-forward-free access; SSH is not opened at all (SSM is used)."
  type        = string
}

variable "instance_profile_name" {
  description = "Existing instance profile (Learner Lab cannot create IAM roles)."
  type        = string
  default     = "LabInstanceProfile"
}

variable "server_instance_type" {
  description = "k3s server: control plane, Traefik ingress, Prometheus and Grafana."
  type        = string
  default     = "t3.medium"
}

variable "agent_instance_type" {
  description = "k3s agent: app replicas, Fluent Bit."
  type        = string
  default     = "t3.small"
}

variable "db_instance_type" {
  description = "Self-hosted MySQL VM."
  type        = string
  default     = "t3.small"
}

variable "enable_nat" {
  description = "NAT gateway for the private subnets (package installs, ECR pulls). Costs ~$0.045/h, so the stack is destroyed after each session."
  type        = bool
  default     = true
}

variable "backup_retention_days" {
  description = "Variant backup_retention_days: lifecycle expiry on the backup bucket."
  type        = number
  default     = 14
}

variable "backup_cron_utc" {
  description = "Variant backup_cron_utc, applied as a systemd timer on the DB VM."
  type        = string
  default     = "49 3 * * *"
}

variable "password_min_length" {
  description = "Variant password_min_length (MySQL validate_password.length)."
  type        = number
  default     = 12
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for pod logs."
  type        = number
  default     = 7
}

variable "repo_raw_url" {
  description = "Raw URL of this public repository's main branch (bootstrap downloads nothing secret from it)."
  type        = string
  default     = "https://raw.githubusercontent.com/darhanqfzx/dv-darkhan-kunanbai-3312-campus-platform/main"
}

# Object storage, container registry, secret placeholders and the log group.

data "aws_caller_identity" "me" {}

locals {
  bucket_suffix = substr(sha1(data.aws_caller_identity.me.account_id), 0, 8)
}

# ---------- S3 buckets ----------
# The aws_s3_bucket resource always reads the object lock configuration, which the
# Learner Lab service control policy denies (403 AccessDenied). The two buckets are
# therefore created and deleted by ops/s3-bucket.sh; every setting below (lifecycle,
# versioning, encryption, public access block) is still a normal Terraform resource.
# On destroy the script deletes all object versions first (like force_destroy).
locals {
  bucket_names = {
    backups = "${var.prefix}-backups-${local.bucket_suffix}"
    uploads = "${var.prefix}-uploads-${local.bucket_suffix}"
  }
}

resource "terraform_data" "bucket" {
  for_each = local.bucket_names

  input = {
    name   = each.value
    tag    = "${var.prefix}-${each.key}"
    script = abspath("${path.module}/../../ops/s3-bucket.sh")
  }

  provisioner "local-exec" {
    command = "${self.input.script} create ${self.input.name} ${self.input.tag}"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "${self.input.script} destroy ${self.input.name}"
  }
}

locals {
  backups_bucket = terraform_data.bucket["backups"].output.name
  uploads_bucket = terraform_data.bucket["uploads"].output.name
}

# backups: variant backup_retention_days = 14
resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = local.backups_bucket
  rule {
    id     = "expire-dumps-${var.backup_retention_days}d"
    status = "Enabled"
    filter { prefix = "mysql/" }
    expiration { days = var.backup_retention_days }
    noncurrent_version_expiration { noncurrent_days = 1 }
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
}

# uploads: attachments uploaded through the app
resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  bucket = local.uploads_bucket
  rule {
    id     = "old-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration { noncurrent_days = 7 }
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
}

# common settings for both buckets: private, encrypted, versioned
locals {
  buckets = { backups = local.backups_bucket, uploads = local.uploads_bucket }
}

resource "aws_s3_bucket_public_access_block" "backups" {
  bucket                  = local.backups_bucket
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket                  = local.uploads_bucket
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "all" {
  for_each = local.buckets
  bucket   = each.value
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_versioning" "all" {
  for_each = local.buckets
  bucket   = each.value
  versioning_configuration { status = "Enabled" }
}

# ---------- ECR: images tagged by git SHA and semver, never latest ----------
resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}-app"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
  encryption_configuration { encryption_type = "AES256" }
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep the last 20 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 20 }
      action       = { type = "expire" }
    }]
  })
}

# ---------- SSM Parameter Store: secret placeholders ----------
# Terraform only creates the parameters with a placeholder. Real values are
# generated on the VMs at boot (db passwords, k3s token) or by
# ops/sync-secrets.sh (SECRET_KEY) and are never in git, tfvars or state.
locals {
  secret_names = ["db/admin_password", "db/app_rw_password", "db/app_ro_password", "db/exporter_password", "app/secret_key", "k3s/token", "grafana/admin_password"]
}

resource "aws_ssm_parameter" "secret" {
  for_each    = toset(local.secret_names)
  name        = "/${var.prefix}/${each.value}"
  description = "Managed outside Terraform; placeholder until set at boot or by ops/sync-secrets.sh"
  type        = "SecureString"
  value       = "PLACEHOLDER"
  lifecycle { ignore_changes = [value] }
}

# ---------- CloudWatch Logs for Fluent Bit (logging_stack cloud-logging-fluentbit) ----------
resource "aws_cloudwatch_log_group" "pods" {
  name              = "/${var.prefix}/pods"
  retention_in_days = var.log_retention_days
}

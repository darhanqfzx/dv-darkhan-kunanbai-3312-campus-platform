# Three VMs, all bootstrapped by user data (no manual steps):
#   k3s server (public subnet a, public IP)  - control plane, Traefik ingress, monitoring
#   k3s agent  (private subnet b)            - app replicas            => cluster k3s-2-nodes
#   MySQL VM   (db subnet a, no public IP)   - self-hosted MySQL 8.4, backups to S3
# All use LabInstanceProfile: no AWS keys on any VM or pod.

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  server_ip = cidrhost(local.public_cidrs[0], 10)
  db_ip     = cidrhost(local.db_cidrs[0], 10)

  common_tpl = {
    prefix = var.prefix
    region = var.region
  }
}

resource "aws_instance" "server" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.server_instance_type
  subnet_id                   = aws_subnet.public[0].id
  private_ip                  = local.server_ip
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.server.id]
  iam_instance_profile        = var.instance_profile_name

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 2          # pods reach the instance role (S3, CloudWatch)
  }
  root_block_device {
    volume_type = "gp3"
    volume_size = 30
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/k3s-server.sh.tftpl", merge(local.common_tpl, {
    ecr_registry = split("/", aws_ecr_repository.app.repository_url)[0]
  }))
  user_data_replace_on_change = true

  tags = { Name = "${var.prefix}-k3s-server", Role = "k3s-server" }
}

resource "aws_instance" "agent" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.agent_instance_type
  subnet_id              = aws_subnet.private[1].id
  vpc_security_group_ids = [aws_security_group.agent.id]
  iam_instance_profile   = var.instance_profile_name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }
  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/k3s-agent.sh.tftpl", merge(local.common_tpl, {
    server_ip = local.server_ip
  }))
  user_data_replace_on_change = true

  depends_on = [aws_nat_gateway.nat, aws_instance.server]
  tags       = { Name = "${var.prefix}-k3s-agent", Role = "k3s-agent" }
}

resource "aws_instance" "db" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.db_instance_type
  subnet_id              = aws_subnet.db[0].id
  private_ip             = local.db_ip
  vpc_security_group_ids = [aws_security_group.db.id]
  iam_instance_profile   = var.instance_profile_name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/mysql.sh.tftpl", merge(local.common_tpl, {
    bucket              = aws_s3_bucket.backups.id
    password_min_length = var.password_min_length
    backup_on_calendar  = local.backup_on_calendar
    app_cidr            = "10.230.%"
    backup_sh           = base64gzip(file("${path.module}/../../ops/backup.sh"))
    restore_sh          = base64gzip(file("${path.module}/../../ops/restore.sh"))
    healthcheck_sh      = base64gzip(file("${path.module}/../../ops/healthcheck.sh"))
    rotate_sh           = base64gzip(file("${path.module}/../../ops/rotate-db-password.sh"))
  }))
  user_data_replace_on_change = true

  depends_on = [aws_nat_gateway.nat]
  tags       = { Name = "${var.prefix}-mysql", Role = "mysql-primary" }
}

# backup_cron_utc "49 3 * * *" -> systemd OnCalendar "*-*-* 03:49:00 UTC"
locals {
  cron_parts         = split(" ", var.backup_cron_utc)
  backup_on_calendar = format("*-*-* %02d:%02d:00 UTC", tonumber(local.cron_parts[1]), tonumber(local.cron_parts[0]))
}

output "app_url" {
  description = "App through the Traefik ingress on the k3s server."
  value       = "http://${aws_instance.server.public_ip}/"
}

output "server_public_ip" {
  description = "Public IP of the k3s server (only 80/443 open; 6443 from admin_cidr)."
  value       = aws_instance.server.public_ip
}

output "instance_ids" {
  description = "Instance IDs for SSM Session Manager (aws ssm start-session --target <id>)."
  value = {
    server = aws_instance.server.id
    agent  = aws_instance.agent.id
    mysql  = aws_instance.db.id
  }
}

output "db_private_ip" {
  description = "MySQL VM private IP (not reachable from the internet)."
  value       = aws_instance.db.private_ip
}

output "ecr_repository_url" {
  description = "Push images here, tagged by git SHA and semver."
  value       = aws_ecr_repository.app.repository_url
}

output "backup_bucket" {
  description = "S3 bucket with MySQL dumps (lifecycle: 14 days)."
  value       = aws_s3_bucket.backups.id
}

output "uploads_bucket" {
  description = "S3 bucket for attachments (STORAGE_BACKEND=s3)."
  value       = aws_s3_bucket.uploads.id
}

output "ssm_parameters" {
  description = "Names of the secret parameters (values never shown)."
  value       = [for p in aws_ssm_parameter.secret : p.name]
}

output "log_group" {
  description = "CloudWatch log group for pod logs (Fluent Bit)."
  value       = aws_cloudwatch_log_group.pods.name
}

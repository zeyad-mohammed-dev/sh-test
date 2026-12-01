# ---------------------------------------------------------------- results (terraform output)

output "website_url" {
  description = "Open this in the browser. Use it as PUBLIC_URL in the secrets file."
  value       = "http://${aws_lb.app.dns_name}"
}

output "grafana_url" {
  description = "Grafana (after Ansible installs the monitoring). User: admin."
  value       = "http://${aws_instance.k8s.public_ip}:30300"
}

output "k8s_public_ip" {
  value = aws_instance.k8s.public_ip
}

output "k8s_private_ip" {
  description = "The private address of the Kubernetes server."
  value       = aws_instance.k8s.private_ip
}

output "rds_endpoint" {
  value = aws_db_instance.orders.address
}

output "database_url" {
  description = "DATABASE_URL for the secrets file:  terraform output -raw database_url"
  value       = "postgresql://${var.db_username}:${urlencode(var.db_password)}@${aws_db_instance.orders.address}:5432/${var.db_name}"
  sensitive   = true
}

output "s3_bucket" {
  description = "S3_BUCKET for the secrets file."
  value       = aws_s3_bucket.images.bucket
}

output "s3_region" {
  description = "S3_REGION for the secrets file."
  value       = var.region
}

# The inventory file for Ansible, made from the servers we just created
resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/inventory.tftpl", {
    k8s_public_ip    = aws_instance.k8s.public_ip
    k8s_private_ip   = aws_instance.k8s.private_ip
    private_key_path = pathexpand(var.ssh_private_key_path)
  })
}

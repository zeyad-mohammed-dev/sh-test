variable "region" {
  description = "AWS region. eu-central-1 (Frankfurt) is a good default for Egypt."
  type        = string
  default     = "eu-central-1"
}

variable "project" {
  description = "Name used in the names of all resources."
  type        = string
  default     = "shopora"
}

variable "my_ip_cidr" {
  description = "Your public IP with /32, for example 197.55.10.20/32. Only this address can open SSH, kubectl and Grafana."
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip_cidr, 0))
    error_message = "my_ip_cidr must look like 197.55.10.20/32."
  }
}

variable "ssh_public_key_path" {
  description = "Your SSH public key file. It is copied to the servers."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "ssh_private_key_path" {
  description = "The matching private key. Only used to write the Ansible inventory file."
  type        = string
  default     = "~/.ssh/id_ed25519"
}

variable "k8s_instance_type" {
  description = "Size of the Kubernetes server (runs the whole store, Prometheus and Grafana)."
  type        = string
  default     = "t3.large"
}

variable "db_instance_class" {
  description = "Size of the PostgreSQL database (RDS)."
  type        = string
  default     = "db.t3.micro"
}

variable "db_name" {
  description = "Name of the database of the orders service."
  type        = string
  default     = "orders"
}

variable "db_username" {
  description = "Database user."
  type        = string
  default     = "shopora"
}

variable "db_password" {
  description = "Database password (8+ characters, no @ / \" or spaces). Give it with -var or in terraform.tfvars, never in Git."
  type        = string
  sensitive   = true
}

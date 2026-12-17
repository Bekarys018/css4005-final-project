variable "prefix" { type = string }
variable "region" { type = string }
variable "zones" { type = list(string) }
variable "db_subnet_self_link" { type = string }
variable "db_subnet_cidr" { type = string }
variable "app_subnet_cidr" { type = string }
variable "db_tag" { type = string }
variable "db_sa_email" { type = string }
variable "backups_bucket" { type = string }
variable "backup_retention_days" { type = number }
variable "password_min_length" { type = number }
variable "password_require_symbol" { type = bool }

variable "machine_type" {
  type    = string
  default = "e2-small" # small on purpose: $25/month budget
}
variable "data_disk_gb" {
  type    = number
  default = 20
}

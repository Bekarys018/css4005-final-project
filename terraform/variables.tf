# All variant values live in terraform.tfvars (no secrets there).
variable "project_id" { type = string }
variable "region" { type = string }
variable "zones" { type = list(string) }
variable "prefix" { type = string }
variable "app_name" { type = string }
variable "vpc_cidr" { type = string }

# Declared now, used in later stages (database, k3s, monitoring, backups, passwords).
variable "db_engine" { type = string }
variable "traffic_pattern" { type = string }
variable "rpo_minutes" { type = number }
variable "rto_minutes" { type = number }
variable "monthly_budget_usd" { type = number }
variable "hpa_cpu_target" { type = number }
variable "alert_cpu_pct" { type = number }
variable "alert_5xx_per_min" { type = number }
variable "backup_retention_days" { type = number }
variable "password_min_length" { type = number }
variable "password_require_symbol" { type = bool }

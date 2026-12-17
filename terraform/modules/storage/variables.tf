variable "prefix" { type = string }
variable "region" { type = string }
variable "backup_retention_days" { type = number }
variable "k3s_sa_email" { type = string }
variable "db_sa_email" { type = string }

# Bucket names are global. If "<prefix>-files" is taken, set e.g. "-s1".
variable "name_suffix" {
  type    = string
  default = ""
}

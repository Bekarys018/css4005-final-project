variable "project_id" { type = string }
variable "region" { type = string }
variable "prefix" { type = string }

variable "github_repository" {
  type        = string
  description = "GitHub repo allowed to deploy, as LOGIN/REPO"
  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.github_repository)) && !can(regex("REPLACE_ME", var.github_repository))
    error_message = "Set github_repository in terraform.tfvars to your real LOGIN/REPO."
  }
}

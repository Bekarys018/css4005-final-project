variable "prefix" { type = string }
variable "zones" { type = list(string) }
variable "network_name" { type = string }
variable "app_subnet_self_link" { type = string }
variable "app_subnet_cidr" { type = string }
variable "k3s_tag" { type = string }
variable "k3s_sa_email" { type = string }
variable "registry_host" { type = string }

variable "server_machine_type" {
  type    = string
  default = "e2-medium"
}
variable "agent_machine_type" {
  type    = string
  default = "e2-small"
}

module "monitoring" {
  source            = "./modules/monitoring"
  project_id        = var.project_id
  prefix            = var.prefix
  alert_cpu_pct     = var.alert_cpu_pct
  alert_5xx_per_min = var.alert_5xx_per_min
}

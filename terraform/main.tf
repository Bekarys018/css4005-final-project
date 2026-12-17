locals {
  # Created once by terraform/bootstrap (apply that first).
  ci_sa_email = "${var.prefix}-ci@${var.project_id}.iam.gserviceaccount.com"
}

module "network" {
  source   = "./modules/network"
  prefix   = var.prefix
  region   = var.region
  vpc_cidr = var.vpc_cidr
}

module "iam_secrets" {
  source                  = "./modules/iam-secrets"
  prefix                  = var.prefix
  project_id              = var.project_id
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
  ci_sa_email             = local.ci_sa_email
}

module "storage" {
  source                = "./modules/storage"
  prefix                = var.prefix
  region                = var.region
  backup_retention_days = var.backup_retention_days
  k3s_sa_email          = module.iam_secrets.k3s_sa_email
  db_sa_email           = module.iam_secrets.db_sa_email
}

module "database" {
  source                  = "./modules/database"
  prefix                  = var.prefix
  region                  = var.region
  zones                   = var.zones
  db_subnet_self_link     = module.network.subnet_self_links["db"]
  db_subnet_cidr          = module.network.subnet_cidrs["db"]
  app_subnet_cidr         = module.network.subnet_cidrs["app"]
  db_tag                  = module.network.tags["db"]
  db_sa_email             = module.iam_secrets.db_sa_email
  backups_bucket          = module.storage.backups_bucket
  backup_retention_days   = var.backup_retention_days
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol

  depends_on = [module.iam_secrets]
}

module "registry" {
  source       = "./modules/registry"
  prefix       = var.prefix
  project_id   = var.project_id
  region       = var.region
  k3s_sa_email = module.iam_secrets.k3s_sa_email
  ci_sa_email  = local.ci_sa_email
}

module "k3s" {
  source               = "./modules/k3s"
  prefix               = var.prefix
  zones                = var.zones
  network_name         = module.network.network_name
  app_subnet_self_link = module.network.subnet_self_links["app"]
  app_subnet_cidr      = module.network.subnet_cidrs["app"]
  k3s_tag              = module.network.tags["k3s"]
  k3s_sa_email         = module.iam_secrets.k3s_sa_email
  registry_host        = module.registry.host

  depends_on = [module.iam_secrets]
}

module "lb" {
  source = "./modules/lb"
  prefix = var.prefix
  nodes  = module.k3s.nodes
}

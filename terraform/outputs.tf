output "network_name" { value = module.network.network_name }
output "subnet_cidrs" { value = module.network.subnet_cidrs }
output "tags" { value = module.network.tags }

output "k3s_sa_email" { value = module.iam_secrets.k3s_sa_email }
output "db_sa_email" { value = module.iam_secrets.db_sa_email }
output "secret_ids" { value = module.iam_secrets.secret_ids } # names only, never values

output "files_bucket" { value = module.storage.files_bucket }
output "backups_bucket" { value = module.storage.backups_bucket }

output "db_primary_ip" { value = module.database.primary_ip }
output "db_replica_ip" { value = module.database.replica_ip }
output "db_instances" { value = module.database.instances }

output "registry_repo" { value = module.registry.repo_path }
output "k3s_server_ip" { value = module.k3s.server_ip }
output "k3s_instances" { value = module.k3s.instances }

output "lb_ip" { value = module.lb.ip }
output "lb_url" { value = "https://${module.lb.ip}" }
output "backend_service" { value = module.lb.backend_service }

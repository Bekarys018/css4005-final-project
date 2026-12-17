output "network_name" { value = google_compute_network.vpc.name }
output "network_id" { value = google_compute_network.vpc.id }
output "subnet_ids" { value = { for k, s in google_compute_subnetwork.tier : k => s.id } }
output "subnet_self_links" { value = { for k, s in google_compute_subnetwork.tier : k => s.self_link } }
output "subnet_cidrs" { value = local.subnets }
output "tags" {
  value = {
    k3s = local.tag_k3s
    db  = local.tag_db
  }
}

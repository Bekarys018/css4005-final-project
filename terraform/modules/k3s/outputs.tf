output "server_ip" { value = local.server_ip }
output "instances" { value = { for k, i in google_compute_instance_from_template.k3s : k => "${i.name} (${i.zone})" } }
output "nodes" {
  value = { for k, i in google_compute_instance_from_template.k3s : k => {
    zone      = i.zone
    self_link = i.self_link
  } }
}

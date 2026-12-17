output "primary_ip" { value = local.roles["primary"].ip }
output "replica_ip" { value = local.roles["replica"].ip }
output "instances" { value = { for k, i in google_compute_instance_from_template.db : k => "${i.name} (${i.zone})" } }

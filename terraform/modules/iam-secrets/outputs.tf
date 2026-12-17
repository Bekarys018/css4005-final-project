output "k3s_sa_email" { value = google_service_account.k3s.email }
output "db_sa_email" { value = google_service_account.db.email }
output "secret_ids" { value = { for k, s in google_secret_manager_secret.s : k => s.secret_id } }

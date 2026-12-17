output "host" { value = "${var.region}-docker.pkg.dev" }
output "repo_path" { value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.docker.repository_id}" }

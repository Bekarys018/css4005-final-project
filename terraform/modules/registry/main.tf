locals {
  labels = { project = var.prefix }
}

# Vulnerability scanning of pushed images (Artifact Analysis).
resource "google_project_service" "scanning" {
  service            = "containerscanning.googleapis.com"
  disable_on_destroy = false
}

resource "google_artifact_registry_repository" "docker" {
  repository_id = "${var.prefix}-docker"
  location      = var.region
  format        = "DOCKER"
  description   = "Images for ${var.prefix}"
  labels        = local.labels

  # A tag (the git SHA) can never be overwritten.
  docker_config {
    immutable_tags = true
  }

  depends_on = [google_project_service.scanning]
}

# Nodes may only PULL, and only from this repository.
resource "google_artifact_registry_repository_iam_member" "k3s_reader" {
  location   = google_artifact_registry_repository.docker.location
  repository = google_artifact_registry_repository.docker.name
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${var.k3s_sa_email}"
}

# CI may push, and only to this repository.
resource "google_artifact_registry_repository_iam_member" "ci_writer" {
  location   = google_artifact_registry_repository.docker.location
  repository = google_artifact_registry_repository.docker.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${var.ci_sa_email}"
}

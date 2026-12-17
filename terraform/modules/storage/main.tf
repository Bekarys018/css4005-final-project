locals {
  labels = { project = var.prefix }
}

# ---------- Attachments bucket (app) ----------
resource "google_storage_bucket" "files" {
  name                        = "${var.prefix}-files${var.name_suffix}"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true # lets `terraform destroy` clean up; do not use in real production
  labels                      = local.labels

  versioning {
    enabled = true
  }

  # Old versions of overwritten/deleted files go away after 7 days.
  lifecycle_rule {
    condition {
      days_since_noncurrent_time = 7
    }
    action {
      type = "Delete"
    }
  }

  # Attachments move to a cheaper class after 30 days.
  lifecycle_rule {
    condition {
      age            = 30
      matches_prefix = ["attachments/"]
    }
    action {
      type          = "SetStorageClass"
      storage_class = "NEARLINE"
    }
  }
  # Encryption at rest: Google-managed AES-256 by default (CMEK would be an optional extra).
}

# ---------- Backups bucket (logical dumps) ----------
resource "google_storage_bucket" "backups" {
  name                        = "${var.prefix}-backups${var.name_suffix}"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
  labels                      = local.labels

  # Variant: backup retention = 7 days.
  lifecycle_rule {
    condition {
      age = var.backup_retention_days
    }
    action {
      type = "Delete"
    }
  }
}

# ---------- Least-privilege access ----------
# App nodes: read/write objects in the attachments bucket only (+ bucket metadata for /readyz).
resource "google_storage_bucket_iam_member" "k3s_objects" {
  bucket = google_storage_bucket.files.name
  role   = "roles/storage.objectUser"
  member = "serviceAccount:${var.k3s_sa_email}"
}

resource "google_storage_bucket_iam_member" "k3s_bucket_read" {
  bucket = google_storage_bucket.files.name
  role   = "roles/storage.legacyBucketReader"
  member = "serviceAccount:${var.k3s_sa_email}"
}

# DB nodes: write/read dumps in the backups bucket only.
resource "google_storage_bucket_iam_member" "db_backups" {
  bucket = google_storage_bucket.backups.name
  role   = "roles/storage.objectUser"
  member = "serviceAccount:${var.db_sa_email}"
}

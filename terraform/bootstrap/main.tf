# Why a separate root module: Workload Identity pools are soft-deleted for 30 days and their IDs cannot be
# reused, so they must not be part of the destroy/apply cycle of the platform. Apply once, destroy at the very end.

resource "google_project_service" "wif" {
  for_each           = toset(["iamcredentials.googleapis.com", "sts.googleapis.com"])
  service            = each.value
  disable_on_destroy = false
}

resource "google_service_account" "ci" {
  account_id   = "${var.prefix}-ci"
  display_name = "${var.prefix} GitHub Actions"
}

# Least privilege for what CI does: open an IAP tunnel to the k3s API, nothing else at project level.
# Image push and secret reads are granted per resource (registry / secrets) in the platform stack.
resource "google_project_iam_member" "ci" {
  for_each = toset([
    "roles/iap.tunnelResourceAccessor",
    "roles/compute.viewer",
    "roles/serviceusage.serviceUsageConsumer",
  ])
  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.ci.email}"
}

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "${var.prefix}-gh"
  display_name              = "GitHub Actions"
  depends_on                = [google_project_service.wif]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  # Only tokens issued for YOUR repository are accepted.
  attribute_condition = "assertion.repository == \"${var.github_repository}\""

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account_iam_member" "wif" {
  service_account_id = google_service_account.ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repository}"
}

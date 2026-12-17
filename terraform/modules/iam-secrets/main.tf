locals {
  labels = { project = var.prefix }

  # Passwords are 1 char longer than the variant minimum (15 -> 16) and contain a symbol
  # when the variant requires it. Symbols are limited to ones safe in URLs and shell.
  pw_len = var.password_min_length + 1

  secrets = {
    "db-admin"       = { len = local.pw_len, sym = var.password_require_symbol }
    "db-app-rw"      = { len = local.pw_len, sym = var.password_require_symbol }
    "db-app-ro"      = { len = local.pw_len, sym = var.password_require_symbol }
    "db-replication" = { len = local.pw_len, sym = var.password_require_symbol }
    "secret-key"     = { len = 48, sym = false } # app SECRET_KEY, must be >= 32 chars
    "k3s-token"      = { len = 48, sym = false } # k3s join token
  }

  # Who may read which secret (secret-level bindings, not project-wide).
  access = {
    k3s = ["secret-key", "db-app-rw", "k3s-token"]
    db  = ["db-admin", "db-app-rw", "db-app-ro", "db-replication"]
  }
  bindings = merge([
    for sa, names in local.access : {
      for n in names : "${sa}/${n}" => { sa = sa, name = n }
    }
  ]...)
}

# ---------- Service accounts (one per VM role) ----------
resource "google_service_account" "k3s" {
  account_id   = "${var.prefix}-k3s"
  display_name = "${var.prefix} k3s nodes"
}

resource "google_service_account" "db" {
  account_id   = "${var.prefix}-db"
  display_name = "${var.prefix} MySQL servers"
}

# Logs + metrics for the Ops Agent (needed project-wide by design).
resource "google_project_iam_member" "log_writer" {
  for_each = { k3s = google_service_account.k3s.email, db = google_service_account.db.email }
  project  = var.project_id
  role     = "roles/logging.logWriter"
  member   = "serviceAccount:${each.value}"
}

resource "google_project_iam_member" "metric_writer" {
  for_each = { k3s = google_service_account.k3s.email, db = google_service_account.db.email }
  project  = var.project_id
  role     = "roles/monitoring.metricWriter"
  member   = "serviceAccount:${each.value}"
}

# The app signs short-lived download URLs with its own service account (no key files).
resource "google_service_account_iam_member" "k3s_self_sign" {
  service_account_id = google_service_account.k3s.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${google_service_account.k3s.email}"
}

# ---------- Secrets ----------
resource "random_password" "p" {
  for_each         = local.secrets
  length           = each.value.len
  special          = each.value.sym
  min_special      = each.value.sym ? 1 : 0
  min_upper        = 1
  min_lower        = 1
  min_numeric      = 1
  override_special = "!#%^*-_+="
}

resource "google_secret_manager_secret" "s" {
  for_each  = local.secrets
  secret_id = "${var.prefix}-${each.key}"
  labels    = local.labels
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "v" {
  for_each    = local.secrets
  secret      = google_secret_manager_secret.s[each.key].id
  secret_data = random_password.p[each.key].result
}

resource "google_secret_manager_secret_iam_member" "access" {
  for_each  = local.bindings
  secret_id = google_secret_manager_secret.s[each.value.name].id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${each.value.sa == "k3s" ? google_service_account.k3s.email : google_service_account.db.email}"
}

# ---------- CI deploy identity ----------
# The k3s server publishes a namespace-scoped Kubernetes token + CA here at boot; CI reads it.
resource "google_secret_manager_secret" "ci_kube" {
  secret_id = "${var.prefix}-ci-kube"
  labels    = local.labels
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "ci_kube_publish" {
  secret_id = google_secret_manager_secret.ci_kube.id
  role      = "roles/secretmanager.secretVersionAdder"
  member    = "serviceAccount:${google_service_account.k3s.email}"
}

resource "google_secret_manager_secret_iam_member" "ci_kube_read" {
  secret_id = google_secret_manager_secret.ci_kube.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${var.ci_sa_email}"
}

# CI creates the app's Kubernetes Secret at deploy time from these two secrets only.
resource "google_secret_manager_secret_iam_member" "ci_app_secrets" {
  for_each  = toset(["secret-key", "db-app-rw"])
  secret_id = google_secret_manager_secret.s[each.key].id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${var.ci_sa_email}"
}

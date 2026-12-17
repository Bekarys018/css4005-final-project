locals {
  labels = { project = var.prefix }

  roles = {
    primary = { zone = var.zones[0], ip = cidrhost(var.db_subnet_cidr, 2), server_id = 1 }
    replica = { zone = var.zones[1], ip = cidrhost(var.db_subnet_cidr, 3), server_id = 2 }
  }

  # MySQL host patterns derived from the variant CIDR (assumes /24 subnets): 10.128.20.% and 10.128.10.%
  repl_host = "${join(".", slice(split(".", cidrhost(var.db_subnet_cidr, 0)), 0, 3))}.%"
  app_host  = "${join(".", slice(split(".", cidrhost(var.app_subnet_cidr, 0)), 0, 3))}.%"
}

# ---------- Separate data disks (not the OS disk) ----------
resource "google_compute_disk" "data" {
  for_each = local.roles
  name     = "${var.prefix}-db-${each.key}-data"
  zone     = each.value.zone
  type     = "pd-balanced"
  size     = var.data_disk_gb
  labels   = local.labels
  # Encrypted at rest with Google-managed keys by default.
}

# ---------- Hourly snapshots (RPO = 1 h), kept for the variant retention (7 days) ----------
resource "google_compute_resource_policy" "snapshots" {
  name   = "${var.prefix}-db-hourly-snapshots"
  region = var.region

  snapshot_schedule_policy {
    schedule {
      hourly_schedule {
        hours_in_cycle = 1
        start_time     = "00:00"
      }
    }
    retention_policy {
      max_retention_days    = var.backup_retention_days
      on_source_disk_delete = "KEEP_AUTO_SNAPSHOTS"
    }
    snapshot_properties {
      labels            = local.labels
      storage_locations = [var.region]
    }
  }
}

resource "google_compute_disk_resource_policy_attachment" "snapshots" {
  for_each = local.roles
  name     = google_compute_resource_policy.snapshots.name
  disk     = google_compute_disk.data[each.key].name
  zone     = each.value.zone
}

# ---------- Instance templates (one per role) + instances created from them ----------
resource "google_compute_instance_template" "db" {
  for_each     = local.roles
  name_prefix  = "${var.prefix}-db-${each.key}-"
  machine_type = var.machine_type
  tags         = [var.db_tag]
  labels       = local.labels

  disk {
    source_image = "ubuntu-os-cloud/ubuntu-2204-lts"
    auto_delete  = true
    boot         = true
    disk_size_gb = 20
    disk_type    = "pd-balanced"
  }

  disk {
    source      = google_compute_disk.data[each.key].name
    auto_delete = false
    boot        = false
    device_name = "mysql-data"
    mode        = "READ_WRITE"
    type        = "PERSISTENT"
  }

  network_interface {
    subnetwork = var.db_subnet_self_link
    network_ip = each.value.ip
    # no access_config => no public IP
  }

  service_account {
    email  = var.db_sa_email
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  # NO secrets here: the script fetches passwords from Secret Manager with the VM's service account.
  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    startup-script         = file("${path.module}/scripts/startup-db.sh")
    db_role                = each.key
    prefix                 = var.prefix
    primary_ip             = local.roles["primary"].ip
    server_id              = tostring(each.value.server_id)
    repl_host              = local.repl_host
    app_host               = local.app_host
    backups_bucket         = var.backups_bucket
    pw_min_length          = tostring(var.password_min_length)
    pw_require_symbol      = tostring(var.password_require_symbol)
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_from_template" "db" {
  for_each                 = local.roles
  name                     = "${var.prefix}-db-${each.key}"
  zone                     = each.value.zone
  source_instance_template = google_compute_instance_template.db[each.key].self_link_unique
  network_interface {
    subnetwork = var.db_subnet_self_link
    network_ip = each.value.ip
  }
}

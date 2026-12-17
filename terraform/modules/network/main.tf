locals {
  tag_k3s = "${var.prefix}-k3s"
  tag_db  = "${var.prefix}-db"

  # Subnets are carved from the variant CIDR (10.128.0.0/16 -> /24 blocks).
  subnets = {
    public = cidrsubnet(var.vpc_cidr, 8, 0)  # 10.128.0.0/24
    app    = cidrsubnet(var.vpc_cidr, 8, 10) # 10.128.10.0/24
    db     = cidrsubnet(var.vpc_cidr, 8, 20) # 10.128.20.0/24
  }

  # Google front ends / health checkers for the external Application LB.
  google_lb_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
  # IAP TCP forwarding (SSH without public IPs or open port 22).
  iap_ranges = ["35.235.240.0/20"]
}

resource "google_compute_network" "vpc" {
  name                    = "${var.prefix}-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "tier" {
  for_each                 = local.subnets
  name                     = "${var.prefix}-${each.key}"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = each.value
  private_ip_google_access = each.key != "public"
}

# ---------- Egress for private tiers: one Cloud NAT (see ADR: one NAT vs two) ----------
resource "google_compute_router" "router" {
  name    = "${var.prefix}-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "${var.prefix}-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.tier["app"].self_link
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }
  subnetwork {
    name                    = google_compute_subnetwork.tier["db"].self_link
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# ---------- Firewall: deny by default, explicit allows ----------
resource "google_compute_firewall" "deny_all_ingress" {
  name      = "${var.prefix}-deny-all-ingress"
  network   = google_compute_network.vpc.name
  direction = "INGRESS"
  priority  = 65000

  source_ranges = ["0.0.0.0/0"]
  deny {
    protocol = "all"
  }
  log_config {
    metadata = "EXCLUDE_ALL_METADATA"
  }
}

# LB -> app tier only (Google ranges, not the open internet).
resource "google_compute_firewall" "lb_to_app" {
  name          = "${var.prefix}-allow-lb-to-app"
  network       = google_compute_network.vpc.name
  direction     = "INGRESS"
  priority      = 1000
  source_ranges = local.google_lb_ranges
  target_tags   = [local.tag_k3s]
  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }
}

# k3s nodes talk to each other: API, kubelet, flannel VXLAN.
resource "google_compute_firewall" "k3s_internal" {
  name        = "${var.prefix}-allow-k3s-internal"
  network     = google_compute_network.vpc.name
  direction   = "INGRESS"
  priority    = 1000
  source_tags = [local.tag_k3s]
  target_tags = [local.tag_k3s]
  allow {
    protocol = "tcp"
    ports    = ["6443", "10250"]
  }
  allow {
    protocol = "udp"
    ports    = ["8472"]
  }
}

# DB <- app tier only, by network tag (not by CIDR).
resource "google_compute_firewall" "app_to_db" {
  name        = "${var.prefix}-allow-app-to-db"
  network     = google_compute_network.vpc.name
  direction   = "INGRESS"
  priority    = 1000
  source_tags = [local.tag_k3s]
  target_tags = [local.tag_db]
  allow {
    protocol = "tcp"
    ports    = ["3306"]
  }
}

# MySQL replication between primary and replica.
resource "google_compute_firewall" "db_replication" {
  name        = "${var.prefix}-allow-db-replication"
  network     = google_compute_network.vpc.name
  direction   = "INGRESS"
  priority    = 1000
  source_tags = [local.tag_db]
  target_tags = [local.tag_db]
  allow {
    protocol = "tcp"
    ports    = ["3306"]
  }
}

# SSH only through IAP.
resource "google_compute_firewall" "iap_ssh" {
  name          = "${var.prefix}-allow-iap-ssh"
  network       = google_compute_network.vpc.name
  direction     = "INGRESS"
  priority      = 1000
  source_ranges = local.iap_ranges
  target_tags   = [local.tag_k3s, local.tag_db]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

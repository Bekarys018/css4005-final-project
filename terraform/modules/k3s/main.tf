locals {
  labels = { project = var.prefix }

  # k3s-fixed-3-nodes: 1 server + 2 agents over 2 zones. Zone A holds server + agent, zone B one agent.
  nodes = {
    server  = { role = "server", zone = var.zones[0], ip = cidrhost(var.app_subnet_cidr, 10), mt = var.server_machine_type }
    agent-a = { role = "agent", zone = var.zones[0], ip = cidrhost(var.app_subnet_cidr, 11), mt = var.agent_machine_type }
    agent-b = { role = "agent", zone = var.zones[1], ip = cidrhost(var.app_subnet_cidr, 12), mt = var.agent_machine_type }
  }
  server_ip = local.nodes["server"].ip
}

# kubectl from your laptop goes through an IAP tunnel to the API port (no public exposure).
resource "google_compute_firewall" "iap_k3s_api" {
  name          = "${var.prefix}-allow-iap-k3s-api"
  network       = var.network_name
  direction     = "INGRESS"
  priority      = 1000
  source_ranges = ["35.235.240.0/20"]
  target_tags   = [var.k3s_tag]
  allow {
    protocol = "tcp"
    ports    = ["6443"]
  }
}

resource "google_compute_instance_template" "k3s" {
  for_each     = local.nodes
  name_prefix  = "${var.prefix}-k3s-${each.key}-"
  machine_type = each.value.mt
  tags         = [var.k3s_tag]
  labels       = local.labels

  disk {
    source_image = "ubuntu-os-cloud/ubuntu-2204-lts"
    auto_delete  = true
    boot         = true
    disk_size_gb = 20
    disk_type    = "pd-balanced"
  }

  network_interface {
    subnetwork = var.app_subnet_self_link
    network_ip = each.value.ip
    # no access_config => no public IP; the LB reaches the nodes on the private network
  }

  service_account {
    email  = var.k3s_sa_email
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  # NO secrets here: the join token is read from Secret Manager at boot.
  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    startup-script         = file("${path.module}/scripts/startup-k3s.sh")
    k3s_role               = each.value.role
    prefix                 = var.prefix
    server_ip              = local.server_ip
    registry_host          = var.registry_host
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_from_template" "k3s" {
  for_each                 = local.nodes
  name                     = "${var.prefix}-k3s-${each.key}"
  zone                     = each.value.zone
  source_instance_template = google_compute_instance_template.k3s[each.key].self_link_unique
  network_interface {
    subnetwork = var.app_subnet_self_link
    network_ip = each.value.ip
  }
}

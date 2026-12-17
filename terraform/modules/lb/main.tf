locals {
  zone_groups = {
    for z in distinct([for n in var.nodes : n.zone]) :
    z => [for n in var.nodes : n.self_link if n.zone == z]
  }
}

resource "google_compute_global_address" "ip" {
  name = "${var.prefix}-lb-ip"
}

# ---------- One unmanaged instance group per zone (k3s nodes serve HTTP on :80 via Traefik) ----------
resource "google_compute_instance_group" "ig" {
  for_each  = local.zone_groups
  name      = "${var.prefix}-ig-${each.key}"
  zone      = each.key
  instances = each.value

  named_port {
    name = "http"
    port = 80
  }
}

# Health check goes through the ingress to the app's /readyz (DB + storage reachable).
resource "google_compute_health_check" "readyz" {
  name                = "${var.prefix}-hc-readyz"
  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = 80
    request_path = "/readyz"
  }
}

resource "google_compute_backend_service" "app" {
  name                            = "${var.prefix}-backend"
  protocol                        = "HTTP"
  port_name                       = "http"
  load_balancing_scheme           = "EXTERNAL" # classic global Application LB: backends see 130.211.0.0/22 + 35.191.0.0/16 (allowed by our firewall)
  timeout_sec                     = 30
  health_checks                   = [google_compute_health_check.readyz.id]
  connection_draining_timeout_sec = 30

  dynamic "backend" {
    for_each = google_compute_instance_group.ig
    content {
      group           = backend.value.self_link
      balancing_mode  = "UTILIZATION"
      max_utilization = 0.8
      capacity_scaler = 1.0
    }
  }

  log_config {
    enable      = true
    sample_rate = 1.0
  }
}

resource "google_compute_url_map" "https" {
  name            = "${var.prefix}-https-map"
  default_service = google_compute_backend_service.app.id
}

# ---------- TLS: self-signed certificate (no domain). A real domain would use a Google-managed cert. ----------
resource "tls_private_key" "lb" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "lb" {
  private_key_pem = tls_private_key.lb.private_key_pem

  subject {
    common_name  = "${var.prefix}.lb.local"
    organization = var.prefix
  }
  dns_names             = ["${var.prefix}.lb.local"]
  ip_addresses          = [google_compute_global_address.ip.address]
  validity_period_hours = 2160
  early_renewal_hours   = 168
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
}

resource "google_compute_ssl_certificate" "lb" {
  name_prefix = "${var.prefix}-cert-"
  private_key = tls_private_key.lb.private_key_pem
  certificate = tls_self_signed_cert.lb.cert_pem

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_target_https_proxy" "https" {
  name             = "${var.prefix}-https-proxy"
  url_map          = google_compute_url_map.https.id
  ssl_certificates = [google_compute_ssl_certificate.lb.id]
}

resource "google_compute_global_forwarding_rule" "https" {
  name                  = "${var.prefix}-fr-443"
  target                = google_compute_target_https_proxy.https.id
  ip_address            = google_compute_global_address.ip.id
  port_range            = "443"
  ip_protocol           = "TCP"
  load_balancing_scheme = "EXTERNAL"
}

# ---------- Port 80 only redirects to HTTPS ----------
resource "google_compute_url_map" "redirect" {
  name = "${var.prefix}-http-redirect"

  default_url_redirect {
    https_redirect         = true
    redirect_response_code = "MOVED_PERMANENTLY_DEFAULT"
    strip_query            = false
  }
}

resource "google_compute_target_http_proxy" "http" {
  name    = "${var.prefix}-http-proxy"
  url_map = google_compute_url_map.redirect.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "${var.prefix}-fr-80"
  target                = google_compute_target_http_proxy.http.id
  ip_address            = google_compute_global_address.ip.id
  port_range            = "80"
  ip_protocol           = "TCP"
  load_balancing_scheme = "EXTERNAL"
}

locals {
  alerts = {
    cpu = {
      filter    = "resource.type=\"gce_instance\" AND metric.type=\"compute.googleapis.com/instance/cpu/utilization\""
      threshold = var.alert_cpu_pct / 100
    }
    http_5xx = {
      filter    = "resource.type=\"https_lb_rule\" AND metric.type=\"loadbalancing.googleapis.com/https/request_count\" AND metric.labels.response_code_class=\"500\""
      threshold = var.alert_5xx_per_min
    }
    disk = {
      filter    = "resource.type=\"gce_instance\" AND metric.type=\"agent.googleapis.com/disk/percent_used\" AND metric.labels.state=\"used\" AND metric.labels.device = monitoring.regex.full_match(\"/dev/(sd|vd|nvme).*\")"
      threshold = 80
    }
    db_lag = {
      filter    = "resource.type=\"gce_instance\" AND metric.type=\"workload.googleapis.com/mysql.replica.time_behind_source\""
      threshold = 60
    }
  }
}

resource "google_monitoring_alert_policy" "alerts" {
  for_each     = local.alerts
  project      = var.project_id
  display_name = "${var.prefix}-${each.key}"
  combiner     = "OR"
  enabled      = true

  conditions {
    display_name = each.key
    condition_threshold {
      filter          = each.value.filter
      comparison      = "COMPARISON_GT"
      threshold_value = each.value.threshold
      duration        = each.key == "http_5xx" ? "0s" : "60s"
      aggregations {
        alignment_period     = "60s"
        per_series_aligner   = each.key == "http_5xx" ? "ALIGN_SUM" : "ALIGN_MEAN"
        cross_series_reducer = each.key == "http_5xx" ? "REDUCE_SUM" : "REDUCE_NONE"
      }
    }
  }
}

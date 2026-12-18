locals {
  charts = {
    "VM CPU"            = ["compute.googleapis.com/instance/cpu/utilization", "gce_instance", "ALIGN_MEAN"]
    "VM Memory"         = ["agent.googleapis.com/memory/percent_used", "gce_instance", "ALIGN_MEAN"]
    "HTTP requests"     = ["loadbalancing.googleapis.com/https/request_count", "https_lb_rule", "ALIGN_RATE"]
    "HTTP latency p95"  = ["loadbalancing.googleapis.com/https/total_latencies", "https_lb_rule", "ALIGN_PERCENTILE_95"]
    "MySQL threads"     = ["workload.googleapis.com/mysql.threads", "gce_instance", "ALIGN_MEAN"]
    "MySQL replica lag" = ["workload.googleapis.com/mysql.replica.time_behind_source", "gce_instance", "ALIGN_MEAN"]
    "Kubernetes Pods"   = ["custom.googleapis.com/css4005/k8s/pods", "global", "ALIGN_MEAN"]
    "HPA CPU"           = ["custom.googleapis.com/css4005/k8s/hpa_cpu_percent", "global", "ALIGN_MEAN"]
  }
}

resource "google_monitoring_dashboard" "platform" {
  project = var.project_id
  dashboard_json = jsonencode({
    displayName = "${var.prefix} - Medical Appointments"
    gridLayout = {
      columns = 2
      widgets = [for title, metric in local.charts : {
        title = title
        xyChart = {
          dataSets = [{
            timeSeriesQuery = {
              timeSeriesFilter = {
                filter = "metric.type=\"${metric[0]}\" AND resource.type=\"${metric[1]}\""
                aggregation = {
                  alignmentPeriod  = "60s"
                  perSeriesAligner = metric[2]
                }
              }
            }
            plotType = "LINE"
          }]
        }
      }]
    }
  })
}

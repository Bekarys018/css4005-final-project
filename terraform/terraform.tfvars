project_id = "just-genius-517706-i8"
region     = "us-central1"
zones      = ["us-central1-a", "us-central1-b"]

prefix   = "ci-abdulla-bekarys-2637"
app_name = "medical-appointments"
vpc_cidr = "10.128.0.0/16"

db_engine       = "mysql"
traffic_pattern = "spiky"
rpo_minutes     = 60
rto_minutes     = 60

monthly_budget_usd    = 25
hpa_cpu_target        = 70
alert_cpu_pct         = 70
alert_5xx_per_min     = 20
backup_retention_days = 7

password_min_length     = 15
password_require_symbol = true

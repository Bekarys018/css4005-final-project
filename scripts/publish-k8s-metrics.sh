#!/bin/bash
set -euo pipefail
MD=http://metadata.google.internal/computeMetadata/v1
meta() { curl -fsS -H 'Metadata-Flavor: Google' "$MD/$1"; }
PROJECT=$(meta project/project-id)
TOKEN=$(meta instance/service-accounts/default/token | jq -r .access_token)
HPA=$(k3s kubectl -n app get hpa campus-app -o json)
PODS=$(k3s kubectl -n app get pods -l app=campus-app -o json)
NOW=$(date -u +%FT%TZ)
DATA=$(jq -n --arg project "$PROJECT" --arg time "$NOW" \
  --argjson h "$HPA" --argjson p "$PODS" '
  {timeSeries:([
    {name:"pods", value:($p.items|length)},
    {name:"desired_replicas", value:($h.status.desiredReplicas//0)},
    {name:"hpa_cpu_percent", value:($h.status.currentMetrics[0].resource.current.averageUtilization//0)},
    {name:"pod_restarts", value:([$p.items[].status.containerStatuses[]?.restartCount]|add//0)}
  ] | map({
    metric:{type:("custom.googleapis.com/css4005/k8s/"+.name)},
    resource:{type:"global",labels:{project_id:$project}},
    points:[{interval:{endTime:$time},value:{int64Value:(.value|tostring)}}]
  }))}')
curl -fsS -X POST \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "$DATA" \
  "https://monitoring.googleapis.com/v3/projects/$PROJECT/timeSeries"

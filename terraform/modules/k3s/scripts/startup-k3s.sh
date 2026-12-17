#!/bin/bash
# Startup script for k3s nodes (role = server | agent). Idempotent.
set -euo pipefail
exec > >(tee -a /var/log/k3s-startup.log) 2>&1
echo "=== k3s startup $(date -u +%FT%TZ) ==="

MD="http://metadata.google.internal/computeMetadata/v1"
meta() { curl -fsS -H "Metadata-Flavor: Google" "$MD/$1"; }
attr() { meta "instance/attributes/$1"; }

ROLE=$(attr k3s_role); PREFIX=$(attr prefix); PROJECT=$(meta project/project-id)
SERVER_IP=$(attr server_ip); REGISTRY=$(attr registry_host)
MY_IP=$(meta instance/network-interfaces/0/ip)
ZONE=$(meta instance/zone | awk -F/ '{print $NF}')

export DEBIAN_FRONTEND=noninteractive
command -v jq >/dev/null || { apt-get update -y; apt-get install -y jq unattended-upgrades; }

secret() {
  local i token val
  for i in $(seq 1 30); do
    token=$(meta instance/service-accounts/default/token | jq -r .access_token)
    if val=$(curl -fsS -H "Authorization: Bearer $token" \
      "https://secretmanager.googleapis.com/v1/projects/${PROJECT}/secrets/${PREFIX}-$1/versions/latest:access" \
      | jq -r .payload.data | base64 -d) && [ -n "$val" ]; then
      printf '%s' "$val"; return 0
    fi
    sleep 10
  done
  echo "cannot read secret $1" >&2; return 1
}

if systemctl is-active --quiet k3s || systemctl is-active --quiet k3s-agent; then
  echo "k3s already running, skip install"
else
  TOKEN=$(secret k3s-token)
  if [ "$ROLE" = "server" ]; then
    curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL=stable K3S_TOKEN="$TOKEN" sh -s - server \
      --node-ip "$MY_IP" --tls-san "$MY_IP" --secrets-encryption \
      --node-label "topology.kubernetes.io/zone=${ZONE}"
  else
    echo "waiting for k3s server ${SERVER_IP} ..."
    until curl -ksf "https://${SERVER_IP}:6443/ping" >/dev/null; do sleep 10; done
    curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL=stable K3S_URL="https://${SERVER_IP}:6443" K3S_TOKEN="$TOKEN" sh -s - agent \
      --node-ip "$MY_IP" --node-label "topology.kubernetes.io/zone=${ZONE}"
  fi
fi

# ---------- Server only: namespace + image-pull secret, refreshed every 30 min ----------
if [ "$ROLE" = "server" ]; then
  mkdir -p /etc/k3s-platform
  printf 'REGISTRY=%s\n' "$REGISTRY" > /etc/k3s-platform/env
  chmod 0400 /etc/k3s-platform/env

  cat > /usr/local/sbin/refresh-regcred.sh <<'RF'
#!/bin/bash
# Builds the Artifact Registry pull secret from the node service account's short-lived token.
set -euo pipefail
umask 077
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
. /etc/k3s-platform/env
K=/usr/local/bin/k3s
TOKEN=$(curl -fsS -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token | jq -r .access_token)
$K kubectl create namespace app --dry-run=client -o yaml | $K kubectl apply -f -
CFG=$(mktemp)
jq -n --arg s "$REGISTRY" --arg t "$TOKEN" \
  '{auths:{($s):{username:"oauth2accesstoken",password:$t,auth:(("oauth2accesstoken:"+$t)|@base64)}}}' > "$CFG"
$K kubectl -n app create secret generic regcred --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson="$CFG" --dry-run=client -o yaml | $K kubectl apply -f -
rm -f "$CFG"
echo "regcred refreshed $(date -u +%FT%TZ)"
RF
  chmod 0750 /usr/local/sbin/refresh-regcred.sh

  cat > /etc/systemd/system/refresh-regcred.service <<'UNIT'
[Unit]
Description=Refresh image pull secret
After=k3s.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/refresh-regcred.sh
UNIT
  cat > /etc/systemd/system/refresh-regcred.timer <<'UNIT'
[Unit]
Description=Refresh image pull secret every 30 minutes
[Timer]
OnBootSec=1min
OnUnitActiveSec=30min
[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload
  systemctl enable --now refresh-regcred.timer
  for i in $(seq 1 30); do /usr/local/sbin/refresh-regcred.sh && break || sleep 10; done
fi

# ---------- Server only: namespace-scoped deploy identity for CI (token + CA -> Secret Manager) ----------
if [ "$ROLE" = "server" ] && [ ! -f /var/lib/rancher/k3s/.ci-kube-published ]; then
  export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
  K="/usr/local/bin/k3s kubectl"
  $K apply -f - <<'YAML'
apiVersion: v1
kind: ServiceAccount
metadata: {name: deployer, namespace: app}
---
apiVersion: v1
kind: Secret
type: kubernetes.io/service-account-token
metadata:
  name: deployer-token
  namespace: app
  annotations: {kubernetes.io/service-account.name: deployer}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: deployer, namespace: app}
rules:
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["get", "list", "watch", "create", "update", "patch"]
  - apiGroups: ["apps"]
    resources: ["replicasets"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    resources: ["services", "configmaps", "secrets"]
    verbs: ["get", "list", "create", "update", "patch"]
  - apiGroups: [""]
    resources: ["pods", "pods/log", "events"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["networking.k8s.io"]
    resources: ["ingresses"]
    verbs: ["get", "list", "create", "update", "patch"]
  - apiGroups: ["autoscaling"]
    resources: ["horizontalpodautoscalers"]
    verbs: ["get", "list", "create", "update", "patch"]
  - apiGroups: ["policy"]
    resources: ["poddisruptionbudgets"]
    verbs: ["get", "list", "create", "update", "patch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: deployer, namespace: app}
subjects:
  - {kind: ServiceAccount, name: deployer, namespace: app}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: deployer}
YAML
  TOKEN=""
  for i in $(seq 1 30); do
    TOKEN=$($K -n app get secret deployer-token -o jsonpath='{.data.token}' 2>/dev/null | base64 -d || true)
    [ -n "$TOKEN" ] && break; sleep 2
  done
  [ -n "$TOKEN" ] || { echo "deployer token not issued"; exit 1; }
  CA=$(base64 -w0 /var/lib/rancher/k3s/server/tls/server-ca.crt)
  PAYLOAD=$(jq -n --arg t "$TOKEN" --arg ca "$CA" '{token:$t,ca:$ca}' | base64 -w0)
  ATOKEN=$(meta instance/service-accounts/default/token | jq -r .access_token)
  jq -n --arg d "$PAYLOAD" '{payload:{data:$d}}' | curl -fsS -X POST \
    -H "Authorization: Bearer $ATOKEN" -H "Content-Type: application/json" --data @- \
    "https://secretmanager.googleapis.com/v1/projects/${PROJECT}/secrets/${PREFIX}-ci-kube:addVersion" >/dev/null
  touch /var/lib/rancher/k3s/.ci-kube-published
  echo "CI deploy identity published"
fi
echo "=== k3s startup done ==="

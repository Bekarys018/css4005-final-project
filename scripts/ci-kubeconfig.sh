#!/bin/bash
# Build a kubeconfig for the namespace-scoped "deployer" identity (token + CA come from Secret Manager).
# Needs: gcloud authenticated, an IAP tunnel to the k3s API on localhost:6443.
set -euo pipefail
PREFIX=${PREFIX:-ci-abdulla-bekarys-2637}
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/config}
mkdir -p "$(dirname "$KUBECONFIG")"

J=$(gcloud secrets versions access latest --secret="${PREFIX}-ci-kube")
TOKEN=$(jq -r .token <<<"$J")
echo "::add-mask::$TOKEN"
CA_FILE=$(mktemp)
jq -r .ca <<<"$J" | base64 -d > "$CA_FILE"

kubectl config set-cluster k3s --server=https://127.0.0.1:6443 --certificate-authority="$CA_FILE" --embed-certs=true >/dev/null
kubectl config set-credentials deployer --token="$TOKEN" >/dev/null
kubectl config set-context ci --cluster=k3s --user=deployer --namespace=app >/dev/null
kubectl config use-context ci >/dev/null
rm -f "$CA_FILE"
chmod 600 "$KUBECONFIG"
if [ -n "${GITHUB_ENV:-}" ]; then echo "KUBECONFIG=$KUBECONFIG" >> "$GITHUB_ENV"; fi
echo "kubeconfig ready: $KUBECONFIG"

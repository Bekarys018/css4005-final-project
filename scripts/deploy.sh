#!/bin/bash
# Deploy to k3s. Usage: IMAGE=<registry>/campus-app:<sha> scripts/deploy.sh
# Secrets are read from Secret Manager at deploy time and never written to git.
# If the rollout does not become ready, the previous revision is restored and the script fails.
set -euo pipefail
: "${IMAGE:?set IMAGE=...}"
PREFIX=ci-abdulla-bekarys-2637
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/${PREFIX}.yaml}"

# The namespace already exists (created on the node); CI's role is namespace-scoped.
[ "${CI:-}" = "true" ] || kubectl apply -f k8s/00-namespace.yaml

kubectl -n app create secret generic app-secrets \
  --from-file=DB_PASSWORD=<(gcloud secrets versions access latest --secret=${PREFIX}-db-app-rw | tr -d '\n') \
  --from-file=SECRET_KEY=<(gcloud secrets versions access latest --secret=${PREFIX}-secret-key | tr -d '\n') \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f k8s/configmap.yaml -f k8s/service.yaml -f k8s/ingress.yaml -f k8s/hpa.yaml -f k8s/pdb.yaml
sed "s|__IMAGE__|${IMAGE}|" k8s/deployment.yaml | kubectl apply -f -

if ! kubectl -n app rollout status deploy/campus-app --timeout=180s; then
  echo "rollout failed -> rolling back to the previous revision"
  kubectl -n app rollout undo deploy/campus-app
  kubectl -n app rollout status deploy/campus-app --timeout=180s || true
  exit 1
fi
kubectl -n app rollout history deploy/campus-app | tail -n 5

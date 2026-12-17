#!/bin/bash
# Fetch the kubeconfig from the k3s server over IAP. API stays private: use scripts/tunnel.sh to reach it.
set -euo pipefail
PREFIX=ci-abdulla-bekarys-2637; ZONE=us-central1-a
mkdir -p ~/.kube
gcloud compute ssh ${PREFIX}-k3s-server --zone "$ZONE" --tunnel-through-iap \
  --command "sudo cat /etc/rancher/k3s/k3s.yaml" > ~/.kube/${PREFIX}.yaml
chmod 600 ~/.kube/${PREFIX}.yaml
echo "saved ~/.kube/${PREFIX}.yaml  (server URL is https://127.0.0.1:6443: run scripts/tunnel.sh in another terminal)"
echo "then: export KUBECONFIG=~/.kube/${PREFIX}.yaml && kubectl get nodes -L topology.kubernetes.io/zone"

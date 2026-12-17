#!/bin/bash
# Start everything again: database first, then Kubernetes.
set -euo pipefail
P=ci-abdulla-bekarys-2637
A=us-central1-a
B=us-central1-b

gcloud compute instances start ${P}-db-primary --zone $A --quiet
gcloud compute instances start ${P}-db-replica --zone $B --quiet &
gcloud compute instances start ${P}-k3s-server --zone $A --quiet &
wait
gcloud compute instances start ${P}-k3s-agent-a --zone $A --quiet &
gcloud compute instances start ${P}-k3s-agent-b --zone $B --quiet &
wait

echo "Started. Give it 3-5 minutes, then check:"
echo "  kubectl get nodes   (via scripts/tunnel.sh)"
echo "  gcloud compute backend-services get-health ${P}-backend --global"

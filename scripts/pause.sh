#!/bin/bash
# Stop all VMs (disks, data and config are kept).
set -euo pipefail
P=ci-abdulla-bekarys-2637
A=us-central1-a
B=us-central1-b

gcloud compute instances stop ${P}-k3s-agent-a --zone $A --quiet &
gcloud compute instances stop ${P}-k3s-agent-b --zone $B --quiet &
wait
gcloud compute instances stop ${P}-k3s-server --zone $A --quiet &
gcloud compute instances stop ${P}-db-replica --zone $B --quiet &
wait
gcloud compute instances stop ${P}-db-primary --zone $A --quiet

gcloud compute instances list --filter="name~${P}" \
  --format="table(name,zone.basename(),status)"

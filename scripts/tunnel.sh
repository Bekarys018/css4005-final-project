#!/bin/bash
# IAP tunnel to the k3s API (keep this terminal open).
PREFIX=ci-abdulla-bekarys-2637; ZONE=us-central1-a
exec gcloud compute start-iap-tunnel ${PREFIX}-k3s-server 6443 --local-host-port=localhost:6443 --zone "$ZONE"

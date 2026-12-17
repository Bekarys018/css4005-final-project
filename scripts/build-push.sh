#!/bin/bash
# Build the app image and push it to Artifact Registry with an immutable tag (git SHA).
set -euo pipefail
REPO=$(cd terraform && terraform output -raw registry_repo)
TAG=$(git rev-parse --short HEAD)
IMAGE="${REPO}/campus-app:${TAG}"
gcloud auth configure-docker "${REPO%%/*}" -q
docker build -t "$IMAGE" .
docker push "$IMAGE"
echo "IMAGE=$IMAGE"

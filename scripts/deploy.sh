#!/usr/bin/env bash
# Deploys the store to the Kubernetes cluster. GitHub Actions runs it, and you can run it by hand too.
#
#   REGISTRY=ghcr.io/your-github-user IMAGE_TAG=<commit sha> SECRETS_FILE=./k8s/secrets.env ./scripts/deploy.sh
#
# Optional: GHCR_USER and GHCR_TOKEN (a token with read:packages) when the images are private.
# It needs: kubectl (pointing at the cluster, KUBECONFIG) and envsubst.
set -euo pipefail

: "${REGISTRY:?Set REGISTRY (where the images are, for example ghcr.io/your-github-user)}"
: "${IMAGE_TAG:?Set IMAGE_TAG (the version to deploy, the commit sha of the images)}"
: "${SECRETS_FILE:?Set SECRETS_FILE (the file made from k8s/secrets.example.env)}"
export REGISTRY IMAGE_TAG

NS=shopora
cd "$(dirname "$0")/.."

echo "==> 1/6 namespace"
kubectl apply -f k8s/00-namespace.yaml

echo "==> 2/6 secrets (from $SECRETS_FILE), registry login and config"
# --dry-run + apply = create the secret, or update it if it already exists
kubectl -n "$NS" create secret generic shopora-secrets \
  --from-env-file="$SECRETS_FILE" --dry-run=client -o yaml | kubectl apply -f -

# GHCR images are private by default. This login lets the cluster pull them.
if [ -n "${GHCR_USER:-}" ] && [ -n "${GHCR_TOKEN:-}" ]; then
  kubectl -n "$NS" create secret docker-registry ghcr-pull \
    --docker-server=ghcr.io --docker-username="$GHCR_USER" --docker-password="$GHCR_TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f -
else
  echo "(no GHCR_USER / GHCR_TOKEN: the images must be public)"
fi

kubectl apply -f k8s/01-config.yaml

echo "==> 3/6 databases (MongoDB, Redis)"
kubectl apply -f k8s/10-databases.yaml
kubectl -n "$NS" rollout status deployment/mongo --timeout=240s
kubectl -n "$NS" rollout status deployment/redis --timeout=120s

echo "==> 4/6 services (image: $REGISTRY/shopora-<name>:$IMAGE_TAG)"
# envsubst puts REGISTRY and IMAGE_TAG inside the yaml files. Only these two variables are replaced.
for file in k8s/apps/*.yaml; do
  # the single quotes are on purpose: envsubst must receive the variable names, not their values
  # shellcheck disable=SC2016
  envsubst '${REGISTRY} ${IMAGE_TAG}' < "$file" | kubectl apply -f -
done

echo "==> 5/6 waiting for every service to be ready (a broken release stops here)"
for file in k8s/apps/*.yaml; do
  name="$(basename "$file" .yaml)"
  kubectl -n "$NS" rollout status "deployment/$name" --timeout=240s
done

echo "==> 6/6 done"
kubectl -n "$NS" get pods

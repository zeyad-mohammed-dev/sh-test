#!/usr/bin/env bash
# Goes back to the previous version of every service whose new version did not become ready.
# GitHub Actions runs it when the deploy fails. You can also run it by hand:  ./scripts/rollback.sh
#
# Services that are healthy are not touched.
set -uo pipefail

NS=shopora
rolled_back=0

for name in $(kubectl -n "$NS" get deployments -o jsonpath='{.items[*].metadata.name}'); do
  # "rollout status" succeeds only when the latest version is fully ready
  if kubectl -n "$NS" rollout status "deployment/$name" --timeout=5s > /dev/null 2>&1; then
    continue
  fi

  echo "!! $name is not ready, going back to the previous version"
  if kubectl -n "$NS" rollout undo "deployment/$name"; then
    kubectl -n "$NS" rollout status "deployment/$name" --timeout=180s
    rolled_back=$((rolled_back + 1))
  else
    echo "   (no previous version for $name, this may be the first deploy)"
  fi
done

echo "Rolled back $rolled_back service(s)."
kubectl -n "$NS" get pods

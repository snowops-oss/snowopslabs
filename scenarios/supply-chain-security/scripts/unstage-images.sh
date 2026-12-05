#!/usr/bin/env bash
# Puts the shared app back on the image it ran before the scenario and removes
# the learner's verifyImages policy, which no component owns. The policy goes
# first: while it enforces, the original unsigned image cannot roll out.
set -euo pipefail
. "$(dirname "$0")/../../_lib/workload.sh"

NS="$WORKLOAD_NAMESPACE"
APP="$WORKLOAD_NAME"
BASELINE="supply-chain-baseline"
POLICY="verify-signed-images"

kubectl delete clusterpolicy "$POLICY" --ignore-not-found >/dev/null 2>&1 || true
echo "Removed ClusterPolicy $POLICY."

container="$(kubectl -n "$NS" get configmap "$BASELINE" -o 'jsonpath={.data.container}' 2>/dev/null || true)"
image="$(kubectl -n "$NS" get configmap "$BASELINE" -o 'jsonpath={.data.image}' 2>/dev/null || true)"

if [ -n "$container" ] && [ -n "$image" ] && kubectl -n "$NS" get deployment "$APP" >/dev/null 2>&1; then
  now="$(kubectl -n "$NS" get deployment "$APP" \
    -o "jsonpath={.spec.template.spec.containers[?(@.name==\"$container\")].image}" 2>/dev/null || true)"
  if [ "$now" != "$image" ]; then
    kubectl -n "$NS" set image "deployment/$APP" "$container=$image" >/dev/null
    echo "Restored $APP to $image."
  fi
fi

kubectl -n "$NS" delete configmap "$BASELINE" --ignore-not-found >/dev/null 2>&1 || true

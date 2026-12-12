#!/usr/bin/env bash
# The loop behind load.sh: <workers> parallel request loops against one Service
# through the API server's service proxy. Each loop ends when the marker file
# no longer holds this run's token, or after FAULT_LOAD_SECONDS.
#
# Usage: load-loop.sh <marker> <token> <namespace> <service> <port> <path> <workers>
set -u

MARKER="$1"
TOKEN="$2"
URL="/api/v1/namespaces/$3/services/$4:$5/proxy$6"
WORKERS="$7"
END=$(($(date +%s) + ${FAULT_LOAD_SECONDS:-1800}))

worker() {
  while [ "$(cat "$MARKER" 2>/dev/null || true)" = "$TOKEN" ] && [ "$(date +%s)" -lt "$END" ]; do
    # A failed request means the pod is restarting; pause rather than spin.
    kubectl get --raw "$URL" >/dev/null 2>&1 || sleep 1
  done
}

i=0
while [ "$i" -lt "$WORKERS" ]; do
  worker &
  i=$((i + 1))
done
wait

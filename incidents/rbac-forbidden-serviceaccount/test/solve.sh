#!/bin/sh
# The hand fix from solution.md, for the cluster suite: point the RoleBinding at
# the ServiceAccount the reporter runs as, then restart it past the backoff.
set -eu
kubectl -n "$WORKLOAD_NAMESPACE" patch rolebinding pod-reporter --type=json -p \
  '[{"op":"replace","path":"/subjects","value":[{"kind":"ServiceAccount","name":"pod-reporter","namespace":"ops"}]}]'
kubectl -n ops rollout restart deploy/pod-reporter

#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The drill a learner walks, for the cluster suite: a backup with the volume in
# it, a few more orders, the namespace gone, and the restore. Twice, because the
# second round has to tell its own losses from the first one's.
set -eu
. "$PROJECT_ROOT/src/test/cluster/solve-lib.sh"
velero() { kubectl -n velero exec deploy/velero -- /velero "$@"; }
served_again() {
  kubectl -n recovery-customers logs deploy/customers --tail=5 | grep -q "seconds after the one before it"
}

for round in solved-1 solved-2; do
  velero backup create "$round" --include-namespaces recovery-shop --default-volumes-to-fs-backup --wait
  # Orders after the backup are the ones the drill loses.
  sleep "${ORDERS_SECONDS:-15}"
  kubectl delete namespace recovery-shop --timeout=180s
  velero restore create "$round" --from-backup "$round" --wait
  kubectl -n recovery-shop rollout status deployment/shop --timeout=180s
  wait_until 60 "an order in the restored shop" served_again
done

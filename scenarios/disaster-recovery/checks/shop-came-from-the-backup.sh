#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The first shop was destroyed, and the one there now was restored by Velero
# from a backup of this activation that holds the volume.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/../scripts/_recovery.sh"

need_work
need_volume_backups
need_restored_shop
awk -v b="$backup" '$1 == b { found = 1 } END { exit !found }' "$work/backups" ||
  fail "the shop was restored from the backup $backup, which does not hold this shop's volume." \
    "It is older than this activation, it did not complete, or it took no volume data." \
    "Delete the namespace and restore a backup that passes the check before this one."
phase=$(kubectl -n "$VELERO_NS" get restores.velero.io "$restore" -o jsonpath='{.status.phase}' 2>/dev/null) || phase=
[ "$phase" = Completed ] || fail "the restore $restore is ${phase:-not there any more}, not Completed." \
  "Read why: kubectl -n velero exec deploy/velero -- /velero restore describe $restore --details"
echo "OK: the restore $restore brought the shop back from the backup $backup at $restored_at"

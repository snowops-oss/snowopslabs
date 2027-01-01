#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# A backup of this activation completed and holds the whole volume. Velero also
# calls a backup Completed when it took no volume at all.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/../scripts/_recovery.sh"

need_work
need_volume_backups
if [ -s "$work/backups" ]; then
  tail -1 "$work/backups" | {
    read -r name at bytes
    echo "OK: the backup $name holds the shop's volume, $bytes bytes copied from $at on"
  }
  exit 0
fi

# What there is instead says which step is missing. A backup that never started
# has no start time, so the time it was made stands in.
take="kubectl -n velero exec deploy/velero -- /velero backup create <name> --include-namespaces $SHOP_NS --default-volumes-to-fs-backup --wait"
of_shop=$(awk -v ns="$SHOP_NS" '{ list = $0; sub(/^[^[]*\[/, "", list); sub(/\]$/, "", list)
  if (list == "" || list == "*" || index(" " list " ", " " ns " ")) print $1, $2, ($3 == "=" ? $4 : substr($3, 2)) }' "$work/all")
recent=$(echo "$of_shop" | awk -v since="$activated" '$3 >= since && $3 >= last { last = $3; line = $0 } END { print line }')
if [ -z "$of_shop" ]; then
  fail "there is no backup of $SHOP_NS." "Take one: $take"
elif [ -z "$recent" ]; then
  fail "every backup of $SHOP_NS is older than this activation ($activated), so none holds this shop." "Take one: $take"
fi
# shellcheck disable=SC2086 # name, phase and time are words
set -- $recent
phase=${2#=}
[ "$phase" = Completed ] || fail "the backup $1 is ${phase:-not started}, not Completed." \
  "Read why: kubectl -n velero exec deploy/velero -- /velero backup describe $1 --details"
# A shop that was restored empty, or made again, can be backed up as well.
copied=$(awk -v b="$1" -v ns="$SHOP_NS" '$1 == b && $2 == ns && $3 == "Completed" { print $5 }' "$work/volumes")
[ -z "$copied" ] || fail "the backup $1 copied $copied bytes of the shop's volume, and its catalogue alone has $CATALOGUE_BYTES." \
  "The shop had lost its data when you backed it up. Restore an older backup, or stage the drill again: labctl scenario reset disaster-recovery"
fail "the backup $1 is Completed, and holds no copy of the volume the orders are on." \
  "See what it took: kubectl -n velero exec deploy/velero -- /velero backup describe $1 --details" \
  "Take one that includes it: $take"

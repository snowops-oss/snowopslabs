#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Removes what the drill left in Velero: schedules, backups and restores that
# name one of its two namespaces, with their data in the bucket. They would
# otherwise outlive the drill. A backup of the whole cluster stays, with its data.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/_recovery.sh"

# of_drill <kind> <path to the namespaces> prints the objects that name the shop
# or its customers: "<name> [<phase>] <backup>". The last is empty but for
# restores.
of_drill() {
  listed=$(kubectl -n "$VELERO_NS" get "$1.velero.io" \
    -o "jsonpath={range .items[*]}{.metadata.name} [{.status.phase}] <{.spec.backupName}> {$2[*]}{\"\\n\"}{end}") ||
    fail "Velero's $1 cannot be read, so the drill's cannot be removed." "Look: labctl platform status backup/velero"
  echo "$listed" |
    awk -v shop="$SHOP_NS" -v customers="$CUSTOMERS_NS" -v backups="${3:-}" \
      '{ from = substr($3, 2, length($3) - 2)
         mine = from != "" && index(" " backups " ", " " from " ")
         for (i = 4; i <= NF; i++) if ($i == shop || $i == customers) mine = 1
         if (mine) print $1, $2 }'
}

if ! kubectl -n "$VELERO_NS" get deployment velero >/dev/null 2>&1; then
  echo "Velero is not installed, so it holds nothing of this drill."
  exit 0
fi
schedules=$(of_drill schedules .spec.template.includedNamespaces) || exit 1
for name in $(echo "$schedules" | awk '{ print $1 }'); do
  kubectl -n "$VELERO_NS" delete schedules.velero.io "$name" --ignore-not-found
done

# Velero does one restore after another, and one that does not end would hold up
# the rest. It leaves the list first, or it would bring the shop back, and a
# restart ends the wait.
backups=$(of_drill backups .spec.includedNamespaces) || exit 1
backups=$(echo "$backups" | awk '{ print $1 }' | tr '\n' ' ')
restores=$(of_drill restores .spec.includedNamespaces "$backups") || exit 1
for name in $(echo "$restores" | awk '{ print $1 }'); do
  kubectl -n "$VELERO_NS" delete restores.velero.io "$name" --ignore-not-found --wait=false
done
if echo "$restores" | grep -Eq '\[(New|InProgress)?\]$'; then
  echo "A restore of this drill has not ended. Restarting Velero, which drops it..."
  kubectl -n "$VELERO_NS" rollout restart deployment/velero
  kubectl -n "$VELERO_NS" rollout status deployment/velero --timeout=120s
fi

# Velero refuses to delete a backup that is still running, and deletes the others
# in the background. Each is asked for once it has ended, and again when an
# earlier teardown asked and Velero could not do it.
asked=" "
waited=0
while :; do
  left=$(of_drill backups .spec.includedNamespaces) || exit 1
  [ -n "$left" ] || break
  for name in $(echo "$left" | awk '$2 ~ /^\[(Completed|PartiallyFailed|Failed|FailedValidation|Deleting)\]$/ { print $1 }'); do
    case "$asked" in
      *" $name "*)
        errors=$(kubectl -n "$VELERO_NS" get deletebackuprequests.velero.io -l "velero.io/backup-name=$name" \
          -o 'jsonpath={.items[*].status.errors[*]}' 2>/dev/null) || errors=
        [ -z "$errors" ] || fail "Velero could not delete the backup $name: $errors" \
          "Is its store there? Look: labctl platform status storage/seaweedfs" \
          "Take the scenario down again once this says Available: kubectl -n $VELERO_NS get backupstoragelocations.velero.io"
        ;;
      *)
        kubectl -n "$VELERO_NS" delete deletebackuprequests.velero.io -l "velero.io/backup-name=$name" --ignore-not-found
        velero_cli backup delete "$name" --confirm </dev/null
        asked="$asked$name "
        ;;
    esac
  done
  [ "$waited" -lt 180 ] || fail "Velero still has backups of this drill after three minutes." \
    "Look: kubectl -n $VELERO_NS get backups.velero.io,restores.velero.io,deletebackuprequests.velero.io" \
    "If one never ends, restart Velero and take the scenario down again: kubectl -n velero rollout restart deploy/velero"
  sleep 3
  waited=$((waited + 3))
done

# The copies of a namespace's volumes share one repository in the bucket, which
# deleting their backups does not empty. It goes as a whole, unless a backup that
# stays, one of the whole cluster, has a copy in it.
store() {
  kubectl -n seaweedfs exec deployment/seaweedfs-all-in-one -- sh -c "echo '$1' | weed shell 2>/dev/null"
}
staying=$(kubectl -n "$VELERO_NS" get backups.velero.io -o 'jsonpath={.items[*].metadata.name}') ||
  fail "Velero's backups cannot be read, so the copies in the bucket stay." "Take the scenario down again."
copies=$(kubectl -n "$VELERO_NS" get podvolumebackups.velero.io \
  -o 'jsonpath={range .items[*]}{.spec.pod.namespace} {.metadata.labels.velero\.io/backup-name}{"\n"}{end}') ||
  fail "Velero's copies of volumes cannot be read, so those in the bucket stay." "Take the scenario down again."
for ns in "$SHOP_NS" "$CUSTOMERS_NS"; do
  if echo "$copies" | awk -v ns="$ns" -v staying=" $staying " '$1 == ns && index(staying, " " $2 " ") { found = 1 } END { exit !found }'; then
    echo "A backup that stays holds copies from $ns, so all copies from it stay in the bucket until a teardown without such a backup."
    continue
  fi
  kubectl -n "$VELERO_NS" delete backuprepositories.velero.io -l "velero.io/volume-namespace=$ns" --ignore-not-found
  store "fs.rm -rf /buckets/velero/kopia/$ns" >/dev/null || true
  # weed shell reports success whatever its commands did, so look again.
  if store "fs.ls /buckets/velero/kopia" | grep -qx "$ns"; then
    fail "the copies of $ns are still in the bucket." "Look: labctl platform status storage/seaweedfs"
  fi
done
echo "Velero holds no backup of this drill any more."

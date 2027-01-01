#!/bin/sh
# shellcheck disable=SC2034  # read by the scripts that source this
# SPDX-License-Identifier: Apache-2.0
#
# Shared by the disaster-recovery scripts and checks; source it, do not run it.
# The customers' record says what the shop accepted and when. Everything measured
# here compares the shop with that record, never with what the shop says itself.

SHOP_NS=recovery-shop
CUSTOMERS_NS=recovery-customers
VELERO_NS=velero
# The bytes of the catalogue. A copy of the volume holds at least these.
CATALOGUE_BYTES=16777216

# fail prints each argument on its own line to stderr and exits 1.
fail() {
  echo "FAIL: $1" >&2
  shift
  for line in "$@"; do
    echo "      $line" >&2
  done
  exit 1
}

# velero_cli runs Velero's command line in the cluster. The Deployment's selector
# also matches the node agent's pods, so this names no container: both kinds of
# pod carry the same image, and with it the command.
velero_cli() {
  kubectl -n "$VELERO_NS" exec deploy/velero -- /velero "$@"
}

# in_pod <namespace> <deployment> <command>... runs a command in its pod. Without
# a pod kubectl would wait a minute for one, longer than a check may take.
in_pod() {
  ns=$1 deploy=$2
  shift 2
  kubectl -n "$ns" exec "deploy/$deploy" --pod-running-timeout=5s -- "$@" 2>/dev/null </dev/null
}

# need_work makes $work, a directory that goes when the script ends.
need_work() {
  work=$(mktemp -d "${TMPDIR:-/tmp}/disaster-recovery.XXXXXX")
  trap 'rm -rf "$work"' EXIT
}

# need_activation sets $activated, when this activation made the customers.
need_activation() {
  activated=$(kubectl get namespace "$CUSTOMERS_NS" -o jsonpath='{.metadata.creationTimestamp}' 2>/dev/null) || activated=
  [ -n "$activated" ] || fail "the namespace $CUSTOMERS_NS cannot be read, so nothing was tested." \
    "Is the lab up? If it is, stage the drill again: labctl scenario reset disaster-recovery"
}

# need_volume_backups writes $work/backups: one line per usable backup of the
# shop's volume, "<backup> <when the copy of the volume began> <bytes>". A
# usable one was taken in this activation, completed, and holds the whole volume.
need_volume_backups() {
  need_activation
  kubectl -n "$VELERO_NS" get backups.velero.io \
    -o 'jsonpath={range .items[*]}{.metadata.name} ={.status.phase} ={.status.startTimestamp} {.metadata.creationTimestamp} [{.spec.includedNamespaces[*]}]{"\n"}{end}' \
    >"$work/all" 2>/dev/null &&
    kubectl -n "$VELERO_NS" get podvolumebackups.velero.io \
      -o 'jsonpath={range .items[?(@.spec.volume=="orders")]}{.metadata.labels.velero\.io/backup-name} {.spec.pod.namespace} {.status.phase} {.status.startTimestamp} {.status.progress.bytesDone} {.status.progress.totalBytes}{"\n"}{end}' \
      >"$work/volumes" 2>/dev/null ||
    fail "Velero's backups cannot be read, so nothing was tested." "Look: labctl platform status backup/velero"
  awk -v ns="$SHOP_NS" -v since="$activated" -v least="$CATALOGUE_BYTES" '
    file == 1 { if ($2 == "=Completed" && substr($3, 2) >= since) good[$1] = 1; next }
    ($1 in good) && $2 == ns && $3 == "Completed" && $5 == $6 && $5 + 0 >= least + 0 { print $1, $4, $5 }
  ' file=1 "$work/all" file=2 "$work/volumes" >"$work/backups"
}

# unfinished_restores prints the names of the restores Velero has not ended yet. One
# into a namespace that still has the shop can wait minutes for a pod that is
# gone, and every restore after it waits as well.
unfinished_restores() {
  { kubectl -n "$VELERO_NS" get restores.velero.io \
    -o 'jsonpath={range .items[*]}{.metadata.name} {.status.phase}{"\n"}{end}' 2>/dev/null || true; } |
    awk 'NF == 1 || $2 == "New" || $2 == "InProgress" { print $1 }'
}

# need_restored_shop stops a check while the shop of the activation still
# stands, while there is none, and while the one there did not come from Velero.
# It reads what need_volume_backups wrote, and sets $restored_at, $backup and
# $restore.
need_restored_shop() {
  first=$(kubectl -n "$CUSTOMERS_NS" get configmap first-shop -o jsonpath='{.data.uid}' 2>/dev/null) || first=
  [ -n "$first" ] || fail "the drill has no note of the shop it started with, so nothing was tested." \
    "Stage it again: labctl scenario reset disaster-recovery"
  now=$(kubectl get namespace "$SHOP_NS" --ignore-not-found \
    -o jsonpath='{.metadata.uid} {.metadata.creationTimestamp} {.status.phase}' 2>/dev/null) ||
    fail "the cluster does not answer, so nothing was tested." "Look: labctl status"
  case "$now" in *Terminating) fail "the namespace $SHOP_NS is still being deleted." "Wait for it to go, then restore it." ;; esac
  waiting=
  [ -n "$now" ] && [ "${now%% *}" = "$first" ] || waiting=$(unfinished_restores | head -1)
  [ -z "$waiting" ] || fail "the restore $waiting has not ended yet. It takes seconds, unless it went into a namespace that still had the shop." \
    "If it does not end, start over: kubectl delete namespace $SHOP_NS --ignore-not-found" \
    "  kubectl -n velero rollout restart deploy/velero" \
    "Then restore your backup into the empty place."
  [ -n "$now" ] || fail "the shop is gone, and its customers are waiting. Bring it back from your backup:" \
    "kubectl -n velero exec deploy/velero -- /velero restore create --from-backup <backup> --wait"
  [ "${now%% *}" != "$first" ] || fail "the shop was never lost, so nothing was recovered yet." \
    "With a backup in hand, destroy it: kubectl delete namespace $SHOP_NS"
  restored_at=${now#* }
  restored_at=${restored_at%% *}
  from=$(kubectl -n "$SHOP_NS" get pvc orders \
    -o 'jsonpath={.metadata.labels.velero\.io/backup-name} {.metadata.labels.velero\.io/restore-name}' 2>/dev/null) || from=
  backup=${from%% *}
  restore=${from#* }
  [ -z "$backup" ] || grep -q "^$backup " "$work/all" ||
    fail "the backup $backup, which this shop came from, has been deleted, so what it held cannot be told." \
      "Take a new backup, and lose and restore the shop once more."
  [ -n "$backup" ] || fail "the volume claim in $SHOP_NS does not come from a Velero restore." \
    "A shop that was made again has new, empty storage. Delete the namespace and restore it."
}

# need_record copies the customers' record to $work/record, and sets $clock to
# the second it was read.
need_record() {
  clock=$(in_pod "$CUSTOMERS_NS" customers date +%s) &&
    in_pod "$CUSTOMERS_NS" customers cat /record/missed.log >"$work/missed" &&
    in_pod "$CUSTOMERS_NS" customers cat /record/orders.log >"$work/record" &&
    [ -s "$work/record" ] || fail "the customers' record cannot be read, so nothing was tested." \
      "Look: kubectl -n $CUSTOMERS_NS get pods"
}

# need_ledger copies the shop's own list of orders to $work/ledger.
need_ledger() {
  in_pod "$SHOP_NS" shop cat /data/orders.log >"$work/ledger" ||
    fail "the shop's orders cannot be read." "It may still be starting. Look: kubectl -n $SHOP_NS get pods"
}

# target <loss|outage> prints the target in seconds.
target() {
  minutes=$(kubectl -n "$CUSTOMERS_NS" get configmap targets -o "jsonpath={.data.$1-minutes}" 2>/dev/null) || minutes=
  case "$minutes" in
    '' | *[!0-9]*) fail "the drill has no $1 target, so nothing was tested." "Stage it again: labctl scenario up disaster-recovery --force" ;;
  esac
  echo $((minutes * 60))
}

# compare reads $work/record, $work/missed and $work/ledger and sets:
#   placed   orders accepted before the shop was lost
#   kept     how many of them the restored shop has, receipt for receipt
#   lost     how many this loss took
#   gone     how many its customers had missed before the backup was taken: lost
#            in an earlier round of the drill
#   holes    how many of the lost it had when the backup copied the volume
#   loss     seconds from the last order kept to the last one placed
#   outage   seconds from the last order before the loss to the first one after
#            the restore, empty while there is none. A shop that was restored
#            empty in between took orders, and was no recovery: when this restore
#            brought back orders its customers had missed, the outage runs from
#            the loss that took them.
#   silence  seconds since the last order of all
compare() {
  copied_at=$(awk -v b="$backup" '$1 == b { print $2; exit }' "$work/backups")
  numbers=$(awk -v cut="$restored_at" -v copied="$copied_at" -v clock="$clock" '
    file == 1 { shop[$0] = 1; next }
    file == 2 {
      order = $2 " " $3
      if ($1 <= copied) missed[order] = ($4 != "back")
      if ($1 < cut) { if ($4 == "back") delete since[order]; else since[order] = $4 }
      next
    }
    { latest = $2 }
    $1 >= cut { if (after == "") after = $2; next }
    {
      placed++; last = $2
      order = $3 " " $4
      if (order in shop) {
        kept++; kept_last = $2; holes += open; open = 0
        if ((order in since) && (begin == "" || since[order] < begin)) begin = since[order]
        next
      }
      if (missed[order]) { gone++; next }
      lost++
      if ($1 < copied) holes++; else open++
    }
    END {
      print placed + 0, kept + 0, lost + 0, gone + 0, holes + 0, (kept ? last - kept_last : 0), clock - latest,
        (after != "" && placed ? after - (begin == "" ? last : begin) : "")
    }' file=1 "$work/ledger" file=2 "$work/missed" file=3 "$work/record")
  # shellcheck disable=SC2086 # one number per word
  set -- $numbers
  placed=$1 kept=$2 lost=$3 gone=$4 holes=$5 loss=$6 silence=$7 outage=${8:-}
  [ "$placed" -gt 0 ] || fail "the customers have no order from before the shop was lost, so there is nothing to compare." \
    "Stage the drill again: labctl scenario reset disaster-recovery"
}

# need_numbers does all of the above, for a check that needs the comparison.
need_numbers() {
  need_work
  need_volume_backups
  need_restored_shop
  need_record
  need_ledger
  compare
}

# spell <seconds> prints them as people say them.
spell() {
  if [ "$1" -lt 120 ]; then
    echo "$1 seconds"
  elif [ "$(($1 % 60))" -eq 0 ]; then
    echo "$(($1 / 60)) minutes"
  else
    echo "$(($1 / 60)) minutes $(($1 % 60)) seconds"
  fi
}

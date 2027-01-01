#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# disaster-recovery compares a restored shop with what its customers wrote
# down. Each check runs against the solved lab, the untouched one, each wrong
# way to get the shop back, and a cluster that cannot answer.

load 'helpers/stub'

setup() {
  stub_setup
  DRILL="$(project_root)/scenarios/disaster-recovery"
  # The defaults are the solved lab: three orders, a backup, two more orders,
  # the loss, and the restore 20 seconds after the last order.
  export UP=yes ACTIVATED=2026-01-01T10:00:00Z FIRST=uid-1 RESTORE_PHASE=Completed RESTORES='' MISSED='' SUM=abc
  export BACKUPS='shop-1 =Completed =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [recovery-shop]'
  export VOLUMES='shop-1 recovery-shop Completed 2026-01-01T10:01:02Z 16777919 16777919'
  export NOW='uid-2 2026-01-01T10:02:00Z Active' FROM='shop-1 restore-1' RESTORED_SUM='abc  /data/catalogue.bin'
  export MAX_LOSS=15 MAX_OUTAGE=10 CLOCK=127
  export BEFORE='2026-01-01T10:00:50Z 50 run-1 r1
2026-01-01T10:00:51Z 51 run-2 r2
2026-01-01T10:01:01Z 61 run-3 r3
2026-01-01T10:01:30Z 90 run-4 r4
2026-01-01T10:01:45Z 105 run-5 r5'
  export AFTER='2026-01-01T10:02:05Z 125 run-6 r6'
  export LEDGER='run-1 r1
run-2 r2
run-3 r3
run-6 r6'
  stub_script kubectl <<'STUB'
[ "$UP" = yes ] || { echo "connection refused" >&2; exit 1; }
case "$*" in
  *"get namespace recovery-customers"*) printf '%s' "$ACTIVATED" ;;
  *"get namespace recovery-shop"*) printf '%s' "$NOW" ;;
  *"get configmap first-shop"*) printf '%s' "$FIRST" ;;
  *"get configmap targets"*loss*) printf '%s' "$MAX_LOSS" ;;
  *"get configmap targets"*) printf '%s' "$MAX_OUTAGE" ;;
  *"get backups.velero.io"*) [ -z "$BACKUPS" ] || printf '%s\n' "$BACKUPS" ;;
  *"get podvolumebackups.velero.io"*) printf '%s\n' "$VOLUMES" ;;
  *"get restores.velero.io restore-1 "*) printf '%s' "$RESTORE_PHASE" ;;
  *"get restores.velero.io"*) printf '%s\n' "$RESTORES" ;;
  *"get pvc orders"*) printf '%s' "$FROM" ;;
  *"cat /record/orders.log"*) [ -z "$BEFORE$AFTER" ] || printf '%s\n' "$BEFORE" "$AFTER" ;;
  *"date +%s"*) echo "$CLOCK" ;;
  *"cat /record/missed.log"*) [ -z "$MISSED" ] || printf '%s\n' "$MISSED" ;;
  *"cat /record/catalogue.sha256"*) printf '%s' "$SUM" ;;
  *"cat /data/orders.log"*) [ "$LEDGER" != GONE ] || exit 1; printf '%s\n' "$LEDGER" ;;
  *"sha256sum /data/catalogue.bin"*) [ -n "$RESTORED_SUM" ] || exit 1; printf '%s\n' "$RESTORED_SUM" ;;
esac
STUB
}

teardown() { stub_teardown; }

EVERY='backup-holds-the-volume shop-came-from-the-backup bytes-came-back loss-within-target outage-within-target'
AFTER_THE_LOSS='shop-came-from-the-backup bytes-came-back loss-within-target outage-within-target'

# refused <check> <text> runs the check and wants it to fail saying <text>.
refused() {
  run sh "$DRILL/checks/$1.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"$2"* ]] || { echo "$1 does not say: $2"; return 1; }
}

@test "recovery: the solved lab passes every check, and says what the recovery cost" {
  for check in $EVERY; do
    run sh "$DRILL/checks/$check.sh"
    assert_success
  done
  run sh "$DRILL/checks/bytes-came-back.sh"
  [[ "$output" == *"3 of 5 orders"* ]] || false
  run sh "$DRILL/checks/loss-within-target.sh"
  [[ "$output" == *"recovery point 44 seconds, 2 orders lost, target 15 minutes"* ]] || false
  run sh "$DRILL/checks/outage-within-target.sh"
  [[ "$output" == *"recovery time 20 seconds, target 10 minutes"* ]] || false
}

@test "recovery: the untouched lab fails, and each check names the next step" {
  export BACKUPS='' VOLUMES='' NOW='uid-1 2026-01-01T10:00:00Z Active' FROM=''
  refused backup-holds-the-volume "there is no backup of recovery-shop"
  for check in $AFTER_THE_LOSS; do
    refused "$check" "the shop was never lost"
  done
}

@test "recovery: a backup without the volume fails, Completed as it is" {
  VOLUMES='' refused backup-holds-the-volume "shop-1 is Completed, and holds no copy of the volume"
  # The copy of another volume, or of another namespace's, does not count.
  VOLUMES='shop-1 other Completed 2026-01-01T10:01:02Z 16777919 16777919' \
    refused backup-holds-the-volume "holds no copy of the volume"
}

@test "recovery: a backup that failed, and one of an already empty shop, both fail" {
  BACKUPS='shop-1 =PartiallyFailed =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [recovery-shop]' \
    refused backup-holds-the-volume "is PartiallyFailed, not Completed"
  VOLUMES='shop-1 recovery-shop Completed 2026-01-01T10:01:02Z 812 812' \
    refused backup-holds-the-volume "copied 812 bytes"
}

@test "recovery: a copy of a part of the volume fails" {
  VOLUMES='shop-1 recovery-shop Completed 2026-01-01T10:01:02Z 16777300 16777919' \
    refused shop-came-from-the-backup "does not hold this shop's volume"
  VOLUMES='shop-1 recovery-shop Failed 2026-01-01T10:01:02Z 16777919 16777919' \
    refused backup-holds-the-volume "holds no copy of the volume"
}

@test "recovery: the newest backup is the one that is explained, whatever its name" {
  export VOLUMES=''
  BACKUPS='a-new =Failed =2026-01-01T10:01:30Z 2026-01-01T10:01:30Z [recovery-shop]
z-old =Completed =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [recovery-shop]' refused backup-holds-the-volume "the backup a-new is Failed"
}

@test "recovery: a backup that never started does not hide a newer one" {
  export VOLUMES=''
  BACKUPS='a-bad =FailedValidation = 2026-01-01T10:00:30Z [recovery-shop]
b-new =InProgress =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [recovery-shop]' \
    refused backup-holds-the-volume "the backup b-new is InProgress"
  BACKUPS='a-bad =FailedValidation = 2026-01-01T10:01:30Z [recovery-shop]
b-old =Completed =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [recovery-shop]' \
    refused backup-holds-the-volume "the backup a-bad is FailedValidation"
}

@test "recovery: a backup from before this activation fails, and so does restoring it" {
  export BACKUPS='shop-1 =Completed =2025-12-31T10:01:00Z 2025-12-31T10:01:00Z [recovery-shop]'
  refused backup-holds-the-volume "is older than this activation"
  refused shop-came-from-the-backup "does not hold this shop's volume"
}

@test "recovery: a backup of something else is not a backup of the shop" {
  VOLUMES='' BACKUPS='shop-1 =Completed =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [recovery-shop-2 default]' \
    refused backup-holds-the-volume "there is no backup of recovery-shop"
  VOLUMES='' BACKUPS='all =Completed =2026-01-01T10:01:00Z 2026-01-01T10:01:00Z [default recovery-shop]' \
    refused backup-holds-the-volume "the backup all is Completed"
}

@test "recovery: a shop that is gone fails everything after the backup" {
  for check in $AFTER_THE_LOSS; do
    NOW='' refused "$check" "the shop is gone"
  done
}

@test "recovery: a shop that was made again instead of restored fails" {
  for check in $AFTER_THE_LOSS; do
    FROM='' refused "$check" "does not come from a Velero restore"
  done
}

@test "recovery: a restored namespace with an empty volume fails" {
  export LEDGER='run-6 r6' RESTORED_SUM=''
  refused bytes-came-back "back and empty: of the 5 orders it had accepted, none is there"
  refused loss-within-target "everything is lost"
  refused outage-within-target "has none of the 5 it had before"
}

@test "recovery: a restore that did not complete fails" {
  RESTORE_PHASE=PartiallyFailed refused shop-came-from-the-backup "is PartiallyFailed, not Completed"
}

@test "recovery: a catalogue that is missing or differs by a byte fails" {
  RESTORED_SUM='' refused bytes-came-back "the catalogue is not"
  RESTORED_SUM='abd  /data/catalogue.bin' refused bytes-came-back "came back with other bytes"
}

@test "recovery: an order from before the backup that is missing or has another receipt fails" {
  LEDGER=$'run-1 r1\nrun-3 r3' refused bytes-came-back "backed up are missing: 1"
  LEDGER=$'run-1 r1\nrun-2 xx\nrun-3 r3' refused bytes-came-back "backed up are missing: 1"
}

@test "recovery: orders the customers missed before the backup are no holes in it" {
  # An earlier round lost run-2, and the customers saw it at 10:00:55.
  export LEDGER=$'run-1 r1\nrun-3 r3' MISSED='2026-01-01T10:00:55Z run-2 r2 51'
  run sh "$DRILL/checks/bytes-came-back.sh"
  assert_success
  run sh "$DRILL/checks/loss-within-target.sh"
  [[ "$output" == *"2 orders lost"* ]] || false
  run sh "$DRILL/scripts/measure.sh"
  [[ "$output" == *"lost in an earlier round         1"* ]] || false
  # Brought back by a later restore before the backup, it is in the shop again.
  MISSED+=$'\n2026-01-01T10:00:58Z run-2 r2 back' refused bytes-came-back "backed up are missing: 1"
  # Missed after the backup was taken, it is one the backup should have held.
  MISSED='2026-01-01T10:02:06Z run-2 r2 105' refused bytes-came-back "backed up are missing: 1"
}

@test "recovery: a restore that has not ended is named, with the way out" {
  for phase in InProgress New ''; do
    for check in $AFTER_THE_LOSS; do
      NOW='' RESTORES="stuck-1 $phase" refused "$check" "the restore stuck-1 has not ended yet"
      [[ "$output" == *"rollout restart deploy/velero"* ]] || false
    done
  done
  NOW='' RESTORES='old-1 Completed' refused bytes-came-back "the shop is gone"
}

@test "recovery: a namespace on its way out is not taken for a shop" {
  for check in $AFTER_THE_LOSS; do
    NOW='uid-1 2026-01-01T10:00:00Z Terminating' refused "$check" "still being deleted"
  done
}

@test "recovery: a loss and an outage over their targets fail with both numbers" {
  MAX_LOSS=0 refused loss-within-target "the last 44 seconds of orders are gone, and the target is 0 seconds"
  MAX_OUTAGE=0 refused outage-within-target "customers waited 20 seconds, and the target is 0 seconds"
}

@test "recovery: customers who are refused now fail, whatever the first order after the restore took" {
  CLOCK=136 refused outage-within-target "customers are refused right now: their last order is 11 seconds old"
  CLOCK=136 run sh "$DRILL/scripts/measure.sh"
  [[ "$output" == *"still running: no order for 11 seconds"* ]] || false
}

@test "recovery: a shop that was restored empty first does not shorten the outage" {
  # Lost after second 61, back and empty at 90, and restored with its data at 125.
  export MISSED='2026-01-01T10:01:30Z run-1 r1 61
2026-01-01T10:01:30Z run-2 r2 61
2026-01-01T10:01:30Z run-3 r3 61'
  run sh "$DRILL/checks/outage-within-target.sh"
  [[ "$output" == *"recovery time 64 seconds"* ]] || false
  # The customers may have seen them come back by now. That changes nothing.
  MISSED+=$'\n2026-01-01T10:02:05Z run-1 r1 back\n2026-01-01T10:02:05Z run-2 r2 back\n2026-01-01T10:02:05Z run-3 r3 back'
  run sh "$DRILL/checks/outage-within-target.sh"
  [[ "$output" == *"recovery time 64 seconds"* ]] || false
  MAX_OUTAGE=1 refused outage-within-target "customers waited 64 seconds"
}

@test "recovery: an empty restore that an earlier round recovered from is no part of this outage" {
  MISSED=$'2026-01-01T10:00:55Z run-1 r1 50\n2026-01-01T10:01:00Z run-1 r1 back' run sh "$DRILL/checks/outage-within-target.sh"
  assert_success
  [[ "$output" == *"recovery time 20 seconds"* ]] || false
}

@test "recovery: an outage that is not over fails" {
  AFTER='' refused outage-within-target "no customer has placed an order since the restore"
}

@test "recovery: nothing is graded when the cluster, the record or the notes cannot be read" {
  for check in $EVERY; do
    UP=no refused "$check" "nothing was tested"
  done
  for check in bytes-came-back loss-within-target outage-within-target; do
    BEFORE='' AFTER='' refused "$check" "nothing was tested"
    LEDGER=GONE refused "$check" "the shop's orders cannot be read"
    FIRST='' refused "$check" "nothing was tested"
  done
  SUM='' refused bytes-came-back "it was not compared"
  MAX_LOSS='' refused loss-within-target "nothing was tested"
}

@test "recovery: a restore whose backup was deleted since is not graded by guesses" {
  export BACKUPS='' VOLUMES='' RESTORES=''
  for check in $AFTER_THE_LOSS; do
    refused "$check" "the backup shop-1, which this shop came from, has been deleted"
  done
}

@test "recovery: measure still shows a short outage after forty minutes of orders" {
  BEFORE=$(awk 'BEGIN { for (s = 1; s <= 2400; s++) printf "2026-01-01T10:00:00Z %d run-%d r%d\n", s, s, s }')
  LEDGER=$(awk 'BEGIN { for (s = 1; s <= 2340; s++) printf "run-%d r%d\n", s, s; print "run-x rx" }')
  CLOCK=2414 AFTER='2026-01-01T10:02:05Z 2413 run-x rx' run sh "$DRILL/scripts/measure.sh"
  assert_success
  line=${lines[0]}
  [[ "$line" == '##'*xxxxxxxxxx*....*'#'* ]] || { echo "$line"; return 1; }
  [ "${#line}" -le 62 ]
}

@test "recovery: measure shows a pause shorter than one character of the picture" {
  # Nine minutes lost, and five seconds without an order.
  BEFORE=$(awk 'BEGIN { for (s = 1; s <= 600; s++) printf "2026-01-01T10:00:00Z %d run-%d r%d\n", s, s, s }')
  LEDGER=$'run-60 r60\nrun-x rx' CLOCK=606 AFTER='2026-01-01T10:02:05Z 605 run-x rx' run sh "$DRILL/scripts/measure.sh"
  assert_success
  [[ "${lines[0]}" == *x.* ]] || { echo "${lines[0]}"; return 1; }
}

@test "recovery: no check changes the cluster" {
  for check in $EVERY; do run sh "$DRILL/checks/$check.sh"; done
  run grep -E 'kubectl.* (apply|create|delete|patch|replace|scale|annotate|label) ' "$STUB_LOG"
  [ "$status" -eq 1 ]
}

@test "recovery: measure prints the numbers the checks grade" {
  run sh "$DRILL/scripts/measure.sh"
  assert_success
  # From second 50 to 125, two seconds to a character.
  [[ "$output" == *"#....#..............x......x.........#"*"(2 s each)"* ]] || false
  [[ "$output" == *"of these in the restored shop    3"* ]] || false
  [[ "$output" == *"(RPO)             44 seconds"* ]] || false
  [[ "$output" == *"(RTO)              20 seconds"* ]] || false
  LEDGER='run-6 r6' AFTER='' run sh "$DRILL/scripts/measure.sh"
  assert_success
  [[ "$output" == *"none: the volume came back empty"* ]] || false
  [[ "$output" == *"still running: the shop is not recovered"* ]] || false
}

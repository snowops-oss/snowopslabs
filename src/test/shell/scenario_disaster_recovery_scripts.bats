#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# disaster-recovery stages a shop and its customers, and its teardown takes the
# drill's backups out of Velero, and no others.

load 'helpers/stub'

setup() {
  stub_setup
  DRILL="$(project_root)/scenarios/disaster-recovery"
  export ORDERS=3 NOTED=no VELERO=yes STUCK=no ERRORS='' READS=yes COPIES='recovery-shop shop-1' LEFT='' RESTORES='r1 [Completed] <shop-1> *'
  export DELETED="$BATS_TEST_TMPDIR/deleted"
  stub_script sleep <<<'exit 0'
  stub_script kubectl <<'STUB'
case "$*" in
  *"get configmap first-shop"*) [ "$NOTED" = yes ] ;;
  *"get namespace recovery-shop"*) printf uid-1 ;;
  *"cat /record/orders.log"*) n=0; while [ "$n" -lt "$ORDERS" ]; do echo order; n=$((n + 1)); done ;;
  *"get deployment velero"*) [ "$VELERO" = yes ] ;;
  *"get restores.velero.io"*) printf '%s\n' "$RESTORES" ;;
  *"jsonpath={.items[*].metadata.name}"*) printf 'other near all' ;;
  *"get podvolumebackups.velero.io"*) printf '%s\n' "$COPIES" ;;
  *"fs.ls /buckets/velero/kopia"*) printf 'go-api\n%s\n' "$LEFT" ;;
  *"get deletebackuprequests"*) printf '%s' "$ERRORS" ;;
  *"get schedules.velero.io"*) printf 'nightly [Enabled] <> recovery-shop\nother [Enabled] <> go-api\n' ;;
  *"backup delete"*) echo "$*" >>"$DELETED" ;;
  *"get backups.velero.io"*)
    [ "$READS" = yes ] || exit 1
    printf 'other [Completed] <> go-api\nnear [Completed] <> recovery-shop-2\nall [Completed] <> \n'
    # A backup goes once its deletion was asked for after it had ended.
    while read -r name phase rest; do
      if grep -q "backup delete $name " "$DELETED" 2>/dev/null && [ "$STUCK" = no ]; then continue; fi
      if [ "$name" = late ] && [ -f "$DELETED" ]; then phase='[Completed]'; fi
      echo "$name $phase $rest"
    done <<EOF
shop-1 [Completed] <> recovery-shop
both [PartiallyFailed] <> go-api recovery-shop
them [Deleting] <> recovery-customers
late [InProgress] <> recovery-shop
EOF
    ;;
esac
STUB
}

teardown() { stub_teardown; }

@test "recovery stage: sends the catalogue and notes which namespace the drill began with" {
  run sh "$DRILL/scripts/stage.sh"
  assert_success
  assert_called kubectl "exec deploy/customers -- python3 /code/send_catalogue.py"
  assert_called kubectl "create configmap first-shop --from-literal=uid=uid-1"
}

@test "recovery stage: a second activation keeps the note, so a drill in progress stays gradable" {
  NOTED=yes run sh "$DRILL/scripts/stage.sh"
  assert_success
  refute_called kubectl "create configmap"
}

@test "recovery stage: a shop that takes no orders stops the activation" {
  ORDERS=0 run sh "$DRILL/scripts/stage.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"the shop takes no orders"* ]] || false
}

@test "recovery teardown: deletes the shop's backups and schedules, and nobody else's" {
  run sh "$DRILL/scripts/unstage.sh"
  assert_success
  assert_called kubectl "delete schedules.velero.io nightly"
  assert_called kubectl "/velero backup delete shop-1 --confirm"
  assert_called kubectl "/velero backup delete both --confirm"
  assert_called kubectl "/velero backup delete them --confirm"
  for ns in recovery-shop recovery-customers; do
    assert_called kubectl "delete backuprepositories.velero.io -l velero.io/volume-namespace=$ns"
    assert_called kubectl "fs.rm -rf /buckets/velero/kopia/$ns'"
  done
  refute_called kubectl "rollout restart"
  for name in other near all; do
    refute_called kubectl "backup delete $name"
    refute_called kubectl "delete schedules.velero.io $name"
  done
}

@test "recovery teardown: a restore that does not end is dropped before the backups are deleted" {
  for phase in '[InProgress]' '[]'; do
    reset_calls
    rm -f "$DELETED"
    RESTORES="r1 $phase <shop-1> *" run sh "$DRILL/scripts/unstage.sh"
    assert_success
    run awk '/delete restores.* r1/ { a = NR } /rollout restart/ { b = NR } /backup delete/ && !c { c = NR } END { exit !(a && a < b && b < c) }' "$STUB_LOG"
    assert_success
  done
}

@test "recovery teardown: somebody else's restore stays, and Velero keeps running" {
  RESTORES='theirs [InProgress] <other> go-api' run sh "$DRILL/scripts/unstage.sh"
  assert_success
  refute_called kubectl "delete restores"
  refute_called kubectl "rollout restart"
}

@test "recovery teardown: a restore of the shop from a backup of everything goes too" {
  RESTORES='r1 [Completed] <all> recovery-shop' run sh "$DRILL/scripts/unstage.sh"
  assert_success
  assert_called kubectl "delete restores.velero.io r1"
}

@test "recovery teardown: a backup that is still running is deleted once it has ended" {
  run sh "$DRILL/scripts/unstage.sh"
  assert_success
  [ "$(tail -1 "$DELETED")" = "-n velero exec deploy/velero -- /velero backup delete late --confirm" ]
}

@test "recovery teardown: a deletion Velero could not do is reported at once, with its reason" {
  STUCK=yes ERRORS='no such host' run sh "$DRILL/scripts/unstage.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not delete the backup"*"no such host"*"storage/seaweedfs"* ]] || false
  [ "$(call_count sleep)" -le 1 ]
}

@test "recovery teardown: nothing is called removed when Velero cannot be read" {
  READS=no run sh "$DRILL/scripts/unstage.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"backups cannot be read"* ]] || false
  [[ "$output" != *"no backup of this drill"* ]] || false
}

@test "recovery teardown: copies that a whole-cluster backup holds stay in the bucket" {
  COPIES=$'recovery-shop shop-1\nrecovery-shop all' run sh "$DRILL/scripts/unstage.sh"
  assert_success
  [[ "$output" == *"holds copies from recovery-shop"* ]] || false
  refute_called kubectl "kopia/recovery-shop'"
  refute_called kubectl "volume-namespace=recovery-shop"
  assert_called kubectl "kopia/recovery-customers'"
}

@test "recovery teardown: copies the store did not delete are reported" {
  LEFT=recovery-shop run sh "$DRILL/scripts/unstage.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"still in the bucket"* ]] || false
}

@test "recovery teardown: backups Velero does not delete are reported, not left in silence" {
  STUCK=yes run sh "$DRILL/scripts/unstage.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"still has backups of this drill"* ]] || false
}

@test "recovery teardown: works when Velero is gone already" {
  VELERO=no run sh "$DRILL/scripts/unstage.sh"
  assert_success
  refute_called kubectl "delete"
}

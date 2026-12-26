#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# mesh-service-identity grades policies by what each caller is answered. Each
# check runs against the solved mesh, the open one, each rule that is too wide,
# and a lab that cannot send a request.

load 'helpers/stub'

setup() {
  stub_setup
  ROOT="$(project_root)"
  CHECKS="$ROOT/scenarios/mesh-service-identity/checks"
  # The defaults are the solved mesh. NONE stands for a pod that is gone.
  export CHARGE=200 CHECKOUT_ADMIN=403 CHECKOUT_REPORT=403 REPORTS_CHARGE=403 REPORTS_READ=200
  export REPORTS_ADMIN=403 CRON_CHARGE=403 CRON_READ=403 SCANNER=000
  stub_script kubectl <<'STUB'
say() { [ "$1" = NONE ] && exit 1; printf '%s' "$1"; [ "$1" != 000 ] || exit 56; exit 0; }
case "$*" in
  *"deploy/checkout"*"/charge"*) say "$CHARGE" ;;
  *"deploy/checkout"*"/admin"*) say "$CHECKOUT_ADMIN" ;;
  *"deploy/checkout"*"/report"*) say "$CHECKOUT_REPORT" ;;
  *"deploy/reports"*"/charge"*) say "$REPORTS_CHARGE" ;;
  *"deploy/reports"*"/admin"*) say "$REPORTS_ADMIN" ;;
  *"deploy/reports"*"/report"*) say "$REPORTS_READ" ;;
  *"deploy/cron"*"/charge"*) say "$CRON_CHARGE" ;;
  *"deploy/cron"*"/report"*) say "$CRON_READ" ;;
  *"deploy/scanner"*) say "$SCANNER" ;;
esac
STUB
}

teardown() { stub_teardown; }

@test "mesh identity: the solved mesh passes all three checks" {
  for check in plaintext-refused only-checkout-charges reports-reads-only; do
    run "$CHECKS/$check.sh"
    assert_success
  done
}

@test "mesh identity: the open mesh fails all three" {
  export CHECKOUT_ADMIN=200 CHECKOUT_REPORT=200 REPORTS_CHARGE=200 REPORTS_ADMIN=200 CRON_CHARGE=200 CRON_READ=200 SCANNER=200
  for check in plaintext-refused only-checkout-charges reports-reads-only; do
    run "$CHECKS/$check.sh"
    [ "$status" -eq 1 ]
  done
}

@test "mesh identity: PERMISSIVE with a deny policy still takes plain text, and fails" {
  SCANNER=403 run "$CHECKS/plaintext-refused.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"plain-text connection"* ]] || false
}

@test "mesh identity: payments being down is not a refusal" {
  CHARGE=000 run "$CHECKS/plaintext-refused.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"proves nothing"* ]] || false
}

@test "mesh identity: a namespace-wide rule and a rule without a path fail" {
  CRON_CHARGE=200 run "$CHECKS/only-checkout-charges.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"default ServiceAccount"* ]] || false
  CHECKOUT_ADMIN=200 run "$CHECKS/only-checkout-charges.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"whole API"* ]] || false
  REPORTS_CHARGE=200 run "$CHECKS/only-checkout-charges.sh"
  [ "$status" -eq 1 ]
}

@test "mesh identity: everyone refused fails on the caller that must get in" {
  CHARGE=403 run "$CHECKS/only-checkout-charges.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"POST /charge got 403, want 200"* ]] || false
  REPORTS_READ=403 run "$CHECKS/reports-reads-only.sh"
  [ "$status" -eq 1 ]
}

@test "mesh identity: reports with checkout's rule widened fails" {
  CHECKOUT_REPORT=200 run "$CHECKS/reports-reads-only.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"rule of its own"* ]] || false
}

@test "mesh identity: a call that gets through may be on a connection from before the policy" {
  CRON_CHARGE=200 run "$CHECKS/only-checkout-charges.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"up to 45 seconds"* ]] || false
  CHARGE=403 run "$CHECKS/only-checkout-charges.sh"
  [ "$status" -eq 1 ]
  [[ "$output" != *"45 seconds"* ]] || false
}

@test "mesh identity: no pod to call from is not a refusal" {
  SCANNER=NONE run "$CHECKS/plaintext-refused.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"nothing was tested"* ]] || false
  CRON_READ=NONE run "$CHECKS/reports-reads-only.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"nothing was tested"* ]] || false
}

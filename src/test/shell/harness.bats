#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# Tests for the stub harness itself. If these fail, every other shell test in
# the repo is untrustworthy - so they run first and assert the harness's own
# contract: recording, failure injection, per-argument rules, and the
# idempotency helpers that W3's provider tests depend on.

load 'helpers/stub'

setup() {
  stub_setup
  stub_command kubectl helm
}

teardown() {
  stub_teardown
}

@test "stubs shadow the real binary on PATH" {
  run command -v kubectl
  [ "$status" -eq 0 ]
  [[ "$output" == "$STUB_BIN/kubectl" ]] || false
}

@test "calls are recorded with their arguments" {
  kubectl get pods -n monitoring
  assert_called kubectl "get pods"
  assert_called kubectl "-n monitoring"
  assert_call_count kubectl 1
}

@test "an unconfigured stub succeeds silently" {
  run helm upgrade --install foo ./chart
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "stub_exit makes a tool fail so failure propagation can be tested" {
  stub_exit helm 1
  run helm upgrade --install foo ./chart
  [ "$status" -eq 1 ]
}

@test "a failing tool aborts a set -euo pipefail script" {
  stub_exit helm 1
  script="$STUB_DIR/script.sh"
  cat >"$script" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
helm upgrade --install foo ./chart
kubectl apply -f after.yaml
EOS
  chmod +x "$script"
  run bash "$script"
  [ "$status" -ne 0 ]
  # The script must not have continued past the failure.
  refute_called kubectl "apply"
}

@test "stub_stdout feeds output back to the script" {
  stub_stdout kubectl "nginx-abc123"
  run kubectl get pods -o name
  [ "$status" -eq 0 ]
  [[ "$output" == "nginx-abc123" ]] || false
}

@test "stub_when matches on arguments, first rule wins" {
  stub_when helm "list" 0 "my-release"
  stub_when helm "upgrade" 1 ""

  run helm list -n default
  [ "$status" -eq 0 ]
  [[ "$output" == "my-release" ]] || false

  run helm upgrade --install my-release ./chart
  [ "$status" -eq 1 ]
}

@test "stub_when falls through to the default when nothing matches" {
  stub_when helm "rollback" 1 ""
  stub_stdout helm "default output"
  run helm status my-release
  [ "$status" -eq 0 ]
  [[ "$output" == "default output" ]] || false
}

@test "refute_called fails when the command was called" {
  kubectl delete ns monitoring
  run refute_called kubectl "delete"
  [ "$status" -ne 0 ]
}

@test "assert_called fails with the recorded calls in its message" {
  kubectl get pods
  run assert_called kubectl "apply"
  [ "$status" -ne 0 ]
  [[ "$output" == *"recorded calls"* ]] || false
  [[ "$output" == *"get pods"* ]] || false
}

@test "assert_success passes when the last run succeeded" {
  run kubectl get pods
  assert_success
}

@test "assert_success fails with the status, output and recorded calls" {
  stub_exit helm 3
  stub_stdout helm "Error: the real reason"
  run helm upgrade --install foo ./chart
  run assert_success
  [ "$status" -ne 0 ]
  [[ "$output" == *"expected status 0, got 3"* ]] || false
  [[ "$output" == *"Error: the real reason"* ]] || false
  [[ "$output" == *"upgrade --install foo ./chart"* ]] || false
}

# A failed test prints the last run's status and output from stub_teardown, so
# a bare [ "$status" -eq 0 ] in any file that uses the harness explains itself.
@test "a failed test shows the last run's status and output" {
  cat >"$STUB_DIR/fails.bats" <<EOS
load '$(project_root)/src/test/shell/helpers/stub'
setup() { stub_setup; stub_command helm; }
teardown() { stub_teardown; }
@test "fails" {
  stub_exit helm 4
  stub_stdout helm "Error: the hidden reason"
  run helm upgrade --install foo ./chart
  [ "\$status" -eq 0 ]
}
@test "passes" {
  run helm upgrade --install foo ./chart
  [ "\$status" -eq 0 ]
}
EOS
  run bats "$STUB_DIR/fails.bats"
  [ "$status" -ne 0 ]
  [[ "$output" == *"last run: status 4"* ]] || false
  [[ "$output" == *"Error: the hidden reason"* ]] || false
  [ "$(printf '%s\n' "$output" | grep -c 'last run:')" -eq 1 ]
}

# kubectl and helm read stdin for "-f -". A shim that exits without reading it
# can close the pipe before the writer is done; under pipefail the writer's
# SIGPIPE fails the script (#49). A writer larger than a pipe buffer always
# hits it, a small one only when the shim wins the race.
big_manifest() {
  awk 'BEGIN { for (i = 0; i < 20000; i++) print "metadata: {name: padding}" }'
}
export -f big_manifest

@test "a shim reads a manifest piped to it with -f -" {
  run bash -c 'set -euo pipefail; big_manifest | kubectl apply -f -; echo applied'
  assert_success
  [[ "$output" == "applied" ]] || false
}

@test "a shim reads stdin for --filename=- and helm's --values -" {
  run bash -c 'set -euo pipefail; big_manifest | kubectl apply --filename=-; big_manifest | helm upgrade --install foo ./chart --values -'
  assert_success
}

@test "a stub_script shim gets the piped manifest even when its body ignores it" {
  stub_script kubectl <<'EOF'
exit 0
EOF
  run bash -c 'set -euo pipefail; big_manifest | kubectl apply -f -'
  assert_success
}

@test "a stub_script body that reads stdin still sees the manifest" {
  stub_script kubectl <<'EOF'
cat >"$STUB_DIR/applied.yaml"
EOF
  printf 'kind: Namespace\n' | kubectl apply -f -
  [ "$(cat "$STUB_DIR/applied.yaml")" = "kind: Namespace" ]
}

@test "a shim leaves stdin alone without -f -" {
  run bash -c 'printf "still here\n" | { kubectl get pods -f manifest.yaml; cat; }'
  assert_success
  [[ "$output" == "still here" ]] || false
}

@test "reset_calls clears history for idempotency assertions" {
  kubectl apply -f a.yaml
  assert_call_count kubectl 1
  reset_calls
  assert_call_count kubectl 0
  refute_called kubectl
}

@test "call_count counts only matching invocations" {
  kubectl apply -f a.yaml
  kubectl apply -f b.yaml
  kubectl get pods
  [ "$(call_count kubectl)" -eq 3 ]
  [ "$(call_count kubectl "apply")" -eq 2 ]
  [ "$(call_count kubectl "delete")" -eq 0 ]
}

@test "project_root resolves the repository root" {
  root="$(project_root)"
  # The Go module now lives under src/; platform/ stays at the content root.
  [ -f "$root/src/go.mod" ]
  [ -d "$root/platform" ]
}

#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# platform/storage/seaweedfs and platform/backup/velero: the access key that is
# made once, the bucket, the CRD upgrade path, and an uninstall that leaves no
# finalizer without a controller.

load 'helpers/stub'

setup() {
  stub_setup
  stub_command helm
  ROOT="$(project_root)"
  STORE="$ROOT/platform/storage/seaweedfs"
  VELERO="$ROOT/platform/backup/velero"
  export KEY=yes BUCKETS='  velero	size:0	chunk:0' CRDS=yes NAMESPACES=yes
  export FED="$BATS_TEST_TMPDIR/fed"
  : >"$FED"
  stub_script kubectl <<'STUB'
case "$*" in
  *"index .data"*access-key*) printf AKEY ;;
  *"index .data"*secret-key*) printf SKEY ;;
  *"get secret seaweedfs-s3"*) [ "$KEY" = yes ] ;;
  *"s3.bucket.list"*) printf '%s\n' "$BUCKETS" ;;
  "create -f -" | "apply -f -") cat >>"$FED" ;;
  *"get crd restores.velero.io"*) [ "$CRDS" = yes ] ;;
  *"get crd -o name"*)
    [ "$CRDS" = yes ] || exit 1
    printf '%s\n' customresourcedefinition.apiextensions.k8s.io/backups.velero.io \
      customresourcedefinition.apiextensions.k8s.io/certificates.cert-manager.io ;;
  "get namespace"*) [ "$NAMESPACES" = yes ] ;;
esac
STUB
}

teardown() { stub_teardown; }

# line_of <name> <arg-substring> prints the call-log line number of the first
# matching call, so a test can assert the order of two calls.
line_of() {
  grep -n "^$1$(printf '\t').*$2" "$STUB_LOG" | head -1 | cut -d: -f1
}

@test "seaweedfs: a first install makes an access key before the chart that reads it" {
  KEY=no SEAWEEDFS_CHART_VERSION=9.9.9 run bash "$STORE/install.sh"
  assert_success
  assert_called helm "upgrade --install seaweedfs seaweedfs/seaweedfs --version 9.9.9"
  [ "$(line_of kubectl 'create -f -')" -lt "$(line_of helm 'upgrade --install')" ]
  key=$(sed -n 's/^  secret-key: //p' "$FED")
  [ "${#key}" -eq 40 ]
  grep -q "\"secretKey\": \"$key\"" "$FED"
  # The key is in the cluster, and not in what the install prints.
  [[ "$output" != *"$key"* ]] || false
}

@test "seaweedfs: two installs do not make the same key" {
  KEY=no run bash "$STORE/install.sh"
  KEY=no run bash "$STORE/install.sh"
  [ "$(sed -n 's/^  secret-key: //p' "$FED" | sort -u | grep -c .)" -eq 2 ]
}

@test "seaweedfs: a second install keeps the key" {
  run bash "$STORE/install.sh"
  assert_success
  refute_called kubectl "create -f -"
}

@test "velero: without the store the install stops before it changes anything, and names the store" {
  KEY=no run bash "$VELERO/install.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"labctl platform up storage/seaweedfs"* ]] || false
  refute_called helm
  refute_called kubectl "create"
}

@test "velero: a store that made no bucket stops the install" {
  for buckets in '' '  velero-old	size:0'; do
    BUCKETS=$buckets run bash "$VELERO/install.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *"has no bucket 'velero'"* ]] || false
  done
  refute_called helm "upgrade --install"
}

@test "velero: the install hands it the store's key, and waits until it reaches the bucket" {
  VELERO_CHART_VERSION=9.9.9 run bash "$VELERO/install.sh"
  assert_success
  grep -q 'aws_access_key_id=AKEY' "$FED"
  grep -q 'aws_secret_access_key=SKEY' "$FED"
  assert_called helm "upgrade --install velero vmware-tanzu/velero --version 9.9.9"
  assert_called kubectl "wait backupstoragelocation/default -n velero --for=jsonpath={.status.phase}=Available"
  [[ "$output" != *SKEY* ]] || false
}

@test "velero: a first install leaves the CRDs to helm" {
  stub_when helm "status velero" 1
  run bash "$VELERO/install.sh"
  assert_success
  refute_called helm "show crds"
  refute_called kubectl "apply --server-side"
}

@test "velero: an upgrade applies the pinned chart's CRDs first, and stops when that fails" {
  run bash "$VELERO/install.sh"
  assert_success
  assert_called helm "show crds vmware-tanzu/velero --version"
  [ "$(line_of kubectl 'apply --server-side')" -lt "$(line_of helm 'upgrade --install')" ]
  reset_calls
  stub_when helm "show crds" 1
  run bash "$VELERO/install.sh"
  [ "$status" -ne 0 ]
  refute_called helm "upgrade --install"
}

@test "velero and seaweedfs: a failing chart fails the install" {
  stub_when helm "upgrade --install" 1
  for dir in "$STORE" "$VELERO"; do
    run bash "$dir/install.sh"
    [ "$status" -ne 0 ]
    [[ "$output" != *"installed successfully"* ]] || false
  done
}

@test "velero: the uninstall deletes restores while the server still runs, and only Velero's CRDs" {
  run bash "$VELERO/uninstall.sh"
  assert_success
  [ "$(line_of kubectl 'delete restores.velero.io --all')" -lt "$(line_of helm uninstall)" ]
  assert_called kubectl "delete customresourcedefinition.apiextensions.k8s.io/backups.velero.io"
  refute_called kubectl "delete customresourcedefinition.apiextensions.k8s.io/certificates.cert-manager.io"
}

@test "velero and seaweedfs: an uninstall on an empty cluster deletes nothing" {
  stub_when helm status 1
  for dir in "$VELERO" "$STORE"; do
    CRDS=no NAMESPACES=no run bash "$dir/uninstall.sh"
    assert_success
  done
  refute_called kubectl delete
  refute_called helm uninstall
}

@test "velero and seaweedfs: status says when they are not installed" {
  NAMESPACES=no run bash "$VELERO/status.sh"
  [[ "$output" == *"Velero is not installed"* ]] || false
  NAMESPACES=no run bash "$STORE/status.sh"
  [[ "$output" == *"SeaweedFS is not installed"* ]] || false
}

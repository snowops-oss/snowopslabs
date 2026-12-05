#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# supply-chain-security stages the app's image in the lab registry as a build
# to sign and an unsigned copy, and teardown puts the shared app back on its
# own image after removing the learner's policy.

load 'helpers/stub'

SIGNED_DIGEST="sha256:1111111111111111111111111111111111111111111111111111111111111111"
UNSIGNED_DIGEST="sha256:2222222222222222222222222222222222222222222222222222222222222222"

setup() {
  stub_setup
  ROOT="$(project_root)"
  SCRIPTS="$ROOT/scenarios/supply-chain-security/scripts"
  export WORKLOAD_NAME=cart WORKLOAD_NAMESPACE=shop
  export APPLIED="$BATS_TEST_TMPDIR/applied"
  : >"$APPLIED"
  export DIGEST_SIGNED="$SIGNED_DIGEST" DIGEST_UNSIGNED="$UNSIGNED_DIGEST"
  stub_script kubectl <<'STUB'
case "$*" in
  "apply -f -") cat >>"$APPLIED" ;;
  *"create configmap"*"--dry-run=client"*) printf 'configmap: %s\n' "$*" ;;
  *"get configmap supply-chain-baseline -o jsonpath={.data.image}"*) printf '%s' "${BASELINE_IMAGE-}" ;;
  *"get configmap supply-chain-baseline -o jsonpath={.data.container}"*) printf '%s' "${BASELINE_CONTAINER-}" ;;
  *"get deployment cart -o jsonpath={.spec.template.spec.containers[0].name}"*) printf 'app' ;;
  *"get deployment cart -o jsonpath={.spec.template.spec.containers[0].image}"*) printf '%s' "${DEPLOY_IMAGE-cart:v1.2.0}" ;;
  *"get deployment cart -o jsonpath={.spec.template.spec.containers[?(@.name"*) printf '%s' "${CURRENT_IMAGE-}" ;;
  *"get deployment cart"*) [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1 ;;
  *"exec -i image-loader -- sh -c"*) cat >/dev/null ;;
  *"skopeo inspect"*":unsigned"*) printf '%s\n' "$DIGEST_UNSIGNED" ;;
  *"skopeo inspect"*) printf '%s\n' "$DIGEST_SIGNED" ;;
esac
exit 0
STUB
  stub_script docker <<'STUB'
case "$*" in
  "image inspect "*) [ "${DOCKER_HAS:-yes}" = yes ] || exit 1 ;;
  "save "*) echo "image-tarball" ;;
esac
exit 0
STUB
}

teardown() {
  stub_teardown
}

stage() {
  run bash "$SCRIPTS/stage-images.sh"
}

# ── stage-images ──────────────────────────────────────────────────────────────

@test "stage-images records the app's image, pushes two copies and records both digests" {
  stage
  [ "$status" -eq 0 ]
  assert_called kubectl "create configmap supply-chain-baseline --from-literal=container=app --from-literal=image=cart:v1.2.0"
  assert_called docker "save cart:v1.2.0"
  assert_called kubectl "skopeo copy --quiet --format v2s2 --dest-tls-verify=false docker-archive:/tmp/app.tar docker://registry.supply-chain.svc.cluster.local:5000/cart:v1.2.0"
  assert_called kubectl "skopeo copy --quiet --format oci --dest-tls-verify=false docker-archive:/tmp/app.tar docker://registry.supply-chain.svc.cluster.local:5000/cart:unsigned"
  assert_called kubectl "--from-literal=candidate=localhost:30500/cart@$SIGNED_DIGEST"
  assert_called kubectl "--from-literal=candidate-in-cluster=registry.supply-chain.svc.cluster.local:5000/cart@$SIGNED_DIGEST"
  assert_called kubectl "--from-literal=unsigned=localhost:30500/cart@$UNSIGNED_DIGEST"
  assert_called kubectl "--from-literal=original=cart:v1.2.0"
  assert_called kubectl "delete pod image-loader"
}

@test "stage-images keeps the image recorded at the first activation" {
  export BASELINE_IMAGE=cart:v1.1.0 DEPLOY_IMAGE="localhost:30500/cart@$SIGNED_DIGEST"
  stage
  [ "$status" -eq 0 ]
  refute_called kubectl "create configmap supply-chain-baseline"
  assert_called docker "save cart:v1.1.0"
  assert_called kubectl "--from-literal=original=cart:v1.1.0"
}

@test "stage-images refuses a recorded image that already comes from the lab registry" {
  export BASELINE_IMAGE="localhost:30500/cart@$SIGNED_DIGEST"
  stage
  [ "$status" -ne 0 ]
  [[ "$output" == *"already from the lab registry"* ]] || false
  refute_called docker save
}

@test "stage-images stops when the app is not deployed" {
  export DEPLOY_EXISTS=no
  stage
  [ "$status" -ne 0 ]
  [[ "$output" == *"labctl app deploy cart"* ]] || false
  refute_called docker
}

@test "stage-images stops when the image is not in the local Docker daemon" {
  export DOCKER_HAS=no
  stage
  [ "$status" -ne 0 ]
  [[ "$output" == *"labctl app build cart"* ]] || false
  refute_called kubectl "skopeo copy"
}

@test "stage-images fails when the registry answers something that is not a digest" {
  export DIGEST_SIGNED="error: connection refused"
  stage
  [ "$status" -ne 0 ]
  [[ "$output" == *"for a digest"* ]] || false
  refute_called kubectl "configmap supply-chain-images"
}

@test "stage-images fails when both copies have the same digest" {
  export DIGEST_UNSIGNED="$SIGNED_DIGEST"
  stage
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot be told apart"* ]] || false
  refute_called kubectl "configmap supply-chain-images"
}

@test "stage-images tags an image with no tag as latest" {
  export DEPLOY_IMAGE=cart
  stage
  [ "$status" -eq 0 ]
  assert_called kubectl "docker://registry.supply-chain.svc.cluster.local:5000/cart:latest"
}

# ── unstage-images ────────────────────────────────────────────────────────────

@test "unstage-images removes the policy before it restores the app's image" {
  export BASELINE_CONTAINER=app BASELINE_IMAGE=cart:v1.2.0 CURRENT_IMAGE="localhost:30500/cart@$SIGNED_DIGEST"
  run bash "$SCRIPTS/unstage-images.sh"
  [ "$status" -eq 0 ]
  policy=$(grep -n 'delete clusterpolicy verify-signed-images' "$STUB_LOG" | cut -d: -f1)
  restore=$(grep -n 'set image deployment/cart app=cart:v1.2.0' "$STUB_LOG" | cut -d: -f1)
  [ -n "$policy" ] && [ -n "$restore" ] && [ "$policy" -lt "$restore" ]
  assert_called kubectl "delete configmap supply-chain-baseline"
}

@test "unstage-images leaves an app already on its own image alone" {
  export BASELINE_CONTAINER=app BASELINE_IMAGE=cart:v1.2.0 CURRENT_IMAGE=cart:v1.2.0
  run bash "$SCRIPTS/unstage-images.sh"
  [ "$status" -eq 0 ]
  refute_called kubectl "set image"
}

@test "unstage-images changes nothing on the app when no image was recorded" {
  run bash "$SCRIPTS/unstage-images.sh"
  [ "$status" -eq 0 ]
  refute_called kubectl "set image"
  assert_called kubectl "delete clusterpolicy verify-signed-images"
}

# ── the address Kyverno reads signatures from ─────────────────────────────────

# Kyverno's registry client dials HTTPS for any host but localhost, loopback
# and private IPs, so the policy names no repository on the cluster DNS name
# and the admission controller reaches the registry at the address pods name.
@test "Kyverno reads signatures from localhost at the registry's NodePort" {
  sc="$ROOT/scenarios/supply-chain-security"
  run grep -E '^[[:space:]]*repository:' "$sc/manifests/verify-images-policy.yaml"
  [ "$status" -eq 1 ]
  node_port=$(sed -n 's/^[[:space:]]*nodePort:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$sc/manifests/registry.yaml")
  [ -n "$node_port" ]
  grep -q "TCP-LISTEN:$node_port,.*bind=127.0.0.1" "$sc/values/kyverno.yaml"
  grep -q 'TCP:registry.supply-chain.svc.cluster.local:5000' "$sc/values/kyverno.yaml"
  grep -q "NODE_REF=\"localhost:$node_port\"" "$sc/scripts/stage-images.sh"
  grep -q 'valuesFile: values/kyverno.yaml' "$sc/scenario.yaml"
}

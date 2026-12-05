#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# supply-chain-security grades a verifyImages policy that enforces in the app's
# namespace, an admission webhook that refuses unsigned images, and a signed
# build that runs. Each check runs against the solved lab, the lab before the
# work, each wrong fix that leaves unsigned images admitted, and a cluster that
# cannot answer.

load 'helpers/stub'

SIGNED_DIGEST="sha256:1111111111111111111111111111111111111111111111111111111111111111"
UNSIGNED_DIGEST="sha256:2222222222222222222222222222222222222222222222222222222222222222"

setup() {
  stub_setup
  ROOT="$(project_root)"
  CHECKS="$ROOT/scenarios/supply-chain-security/checks"
  export WORKLOAD_NAME=cart WORKLOAD_NAMESPACE=shop
  export CANDIDATE="localhost:30500/cart@$SIGNED_DIGEST"
  export IN_CLUSTER="registry.supply-chain.svc.cluster.local:5000/cart@$SIGNED_DIGEST"
  export UNSIGNED="localhost:30500/cart@$UNSIGNED_DIGEST"
  export ORIGINAL="cart:v1.2.0"
  export SIG_SIGNED="sha256-${SIGNED_DIGEST#sha256:}.sig"
  export SIG_UNSIGNED="sha256-${UNSIGNED_DIGEST#sha256:}.sig"
  stub_script kubectl <<'STUB'
deny() {
  echo "Error from server: admission webhook \"mutate.kyverno.svc-fail\" denied the request:"
  echo "resource Pod/shop/probe was blocked due to the following policies"
  echo "verify-signed-images: require-lab-signature: no signatures found"
  exit 1
}
case "$*" in
  *"create -n shop --dry-run=server -f -"*)
    [ "${API_DOWN:-no}" = no ] || { echo "The connection to the server 127.0.0.1:6443 was refused" >&2; exit 1; }
    pod="$(cat)"
    case "$pod" in
      *"image: $UNSIGNED"*) admit="${ADMIT_UNSIGNED:-no}" ;;
      *"image: $ORIGINAL"*) admit="${ADMIT_ORIGINAL:-no}" ;;
      *"image: $CANDIDATE"*) admit="${ADMIT_SIGNED:-yes}" ;;
      *) admit=no ;;
    esac
    case "$admit" in
      yes) echo "pod/probe created (server dry run)" ;;
      other) echo "Error from server (Forbidden): pods \"probe\" is forbidden: exceeded quota" >&2; exit 1 ;;
      *) deny ;;
    esac
    ;;
  *"get configmap supply-chain-images"*)
    [ "${STAGED:-yes}" = yes ] || exit 1
    case "$*" in
      *"{.data.unsigned}"*) printf '%s' "$UNSIGNED" ;;
      *"{.data.original}"*) printf '%s' "$ORIGINAL" ;;
      *"{.data.candidate}"*) printf '%s' "$CANDIDATE" ;;
      *"{.data.candidate-in-cluster}"*) printf '%s' "$IN_CLUSTER" ;;
    esac
    ;;
  *"get --raw /api/v1/namespaces/supply-chain/services/registry:5000/proxy/v2/cart/tags/list"*)
    [ "${REGISTRY_DOWN:-no}" = no ] || exit 1
    printf '{"name":"cart","tags":[%s]}' "${TAGS-\"v1.2.0\",\"unsigned\",\"$SIG_SIGNED\"}"
    ;;
  *"get deployment cart -o jsonpath={.spec.template.spec.containers[*].image}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf '%s' "${DEPLOY_IMAGES-$CANDIDATE}"
    ;;
  *"get pods -o jsonpath="*)
    printf '%b' "${PODS-Running\t$CANDIDATE\ttrue\n}"
    ;;
  *"get clusterpolicies -o jsonpath="*)
    [ "${API_DOWN:-no}" = no ] || exit 1
    printf '%s\n' ${POLICIES-verify-signed-images}
    ;;
  *"get clusterpolicy"*"{.spec.validationFailureAction}"*) printf '%s' "${SPEC_ACTION-Audit}" ;;
  *"get clusterpolicy"*"validationFailureActionOverrides"*) printf '%s' "${OVERRIDES-}" ;;
  *"get clusterpolicy"*"jsonpath={range .spec.rules"*)
    printf '%s\n' "${RULES-require-lab-signature|Enforce|[\"shop\"]||[\"*\"]}"
    ;;
esac
exit 0
STUB
}

teardown() {
  stub_teardown
}

check() {
  run bash "$CHECKS/$1.sh"
}

# ── policy-enforcing ──────────────────────────────────────────────────────────

@test "policy-enforcing passes a verifyImages rule in Enforce that matches the app's namespace" {
  check check-policy-enforcing
  [ "$status" -eq 0 ]
  [[ "$output" == *"verify-signed-images, rule require-lab-signature enforces image signatures in shop"* ]] || false
}

@test "policy-enforcing passes a rule that matches every namespace" {
  export RULES='require-lab-signature|Enforce|||["*"]'
  check check-policy-enforcing
  [ "$status" -eq 0 ]
}

@test "policy-enforcing reads the policy-wide field when the rule sets no action" {
  export RULES='require-lab-signature||["shop"]||["*"]' SPEC_ACTION=Enforce
  check check-policy-enforcing
  [ "$status" -eq 0 ]
}

@test "policy-enforcing fails before any policy is applied" {
  export POLICIES=""
  check check-policy-enforcing
  [ "$status" -ne 0 ]
  [[ "$output" == *"no ClusterPolicy has a verifyImages rule"* ]] || false
}

@test "policy-enforcing fails a policy with no verifyImages rule" {
  export RULES='require-non-root|||'
  check check-policy-enforcing
  [ "$status" -ne 0 ]
  [[ "$output" == *"no ClusterPolicy has a verifyImages rule"* ]] || false
}

@test "policy-enforcing fails each wrong fix, saying why" {
  while IFS='#' read -r rules spec overrides want; do
    export RULES="$rules" SPEC_ACTION="$spec" OVERRIDES="$overrides"
    check check-policy-enforcing
    [ "$status" -ne 0 ] || { echo "passed: $rules / $spec / $overrides"; return 1; }
    [[ "$output" == *"$want"* ]] || { echo "$rules: $output"; return 1; }
  done <<'EOF_CASES'
require-lab-signature|Audit|["shop"]||["*"]#Audit##is in Audit
require-lab-signature||["shop"]||["*"]#Audit##is in Audit
require-lab-signature||["shop"]||["*"]###is in Audit
require-lab-signature|Audit|["shop"]||["*"]#Enforce##is in Audit
require-lab-signature|Enforce|["other"]||["*"]#Audit##matches namespaces ["other"], not shop
require-lab-signature|Enforce|["shop"]|["shop"]|["*"]#Audit##excludes shop
require-lab-signature|Enforce||["*"]|["*"]#Audit##excludes shop
require-lab-signature||["shop"]||["*"]#Enforce#[{"action":"Audit","namespaces":["shop"]}]#overridden to Audit for shop
EOF_CASES
}

@test "policy-enforcing fails when the cluster cannot answer" {
  export API_DOWN=yes
  check check-policy-enforcing
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot list Kyverno ClusterPolicies"* ]] || false
}

# ── unsigned-image-rejected ───────────────────────────────────────────────────

@test "unsigned-image-rejected passes when Kyverno refuses both unsigned images" {
  check check-unsigned-rejected
  [ "$status" -eq 0 ]
  [[ "$output" == *"both $UNSIGNED and $ORIGINAL were denied at admission"* ]] || false
}

@test "unsigned-image-rejected fails before the work, when unsigned images are admitted" {
  # No policy, a policy in Audit, one that excludes the namespace and one that
  # matches nothing all answer admission the same way: the pod is created.
  export ADMIT_UNSIGNED=yes ADMIT_ORIGINAL=yes
  check check-unsigned-rejected
  [ "$status" -ne 0 ]
  [[ "$output" == *"unsigned image $UNSIGNED was ADMITTED in shop"* ]] || false
  [[ "$output" == *"it is in Enforce"* ]] || false
}

@test "unsigned-image-rejected fails a policy whose imageReferences cover only the lab registry" {
  export ADMIT_ORIGINAL=yes
  check check-unsigned-rejected
  [ "$status" -ne 0 ]
  [[ "$output" == *"$ORIGINAL, the app's original unsigned image, was ADMITTED"* ]] || false
}

@test "unsigned-image-rejected fails when the unsigned copy was signed too" {
  export ADMIT_UNSIGNED=yes TAGS="\"v1.2.0\",\"$SIG_SIGNED\",\"$SIG_UNSIGNED\""
  check check-unsigned-rejected
  [ "$status" -ne 0 ]
  [[ "$output" == *"That image has a signature in the lab registry"* ]] || false
}

@test "unsigned-image-rejected fails a refusal that does not come from Kyverno" {
  export ADMIT_UNSIGNED=other
  check check-unsigned-rejected
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not reach admission"* ]] || false
  [[ "$output" == *"exceeded quota"* ]] || false
}

@test "unsigned-image-rejected fails when the cluster cannot answer" {
  export API_DOWN=yes
  check check-unsigned-rejected
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not reach admission"* ]] || false
}

@test "unsigned-image-rejected fails when the staged images are missing" {
  export STAGED=no
  check check-unsigned-rejected
  [ "$status" -ne 0 ]
  [[ "$output" == *"labctl scenario up supply-chain-security --force"* ]] || false
}

# ── signed-image-runs ─────────────────────────────────────────────────────────

@test "signed-image-runs passes a signed build that runs and is admitted" {
  check check-signed-image-runs
  [ "$status" -eq 0 ]
  [[ "$output" == *"The signed build $CANDIDATE runs in shop"* ]] || false
}

@test "signed-image-runs fails before the work: nothing signed, the app on its own image" {
  export TAGS='"v1.2.0","unsigned"' DEPLOY_IMAGES="$ORIGINAL" PODS="Running\t$ORIGINAL\ttrue\n"
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no cosign signature"* ]] || false
}

@test "signed-image-runs fails when only the unsigned copy was signed" {
  export TAGS="\"v1.2.0\",\"$SIG_UNSIGNED\""
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no cosign signature"* ]] || false
}

@test "signed-image-runs fails when the app still runs its original image" {
  export DEPLOY_IMAGES="$ORIGINAL"
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"not the signed build"* ]] || false
}

@test "signed-image-runs fails when the app runs the build by tag, not digest" {
  export DEPLOY_IMAGES="localhost:30500/cart:v1.2.0"
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"not the signed build"* ]] || false
}

@test "signed-image-runs fails when no pod with the signed build is running and ready" {
  while IFS='#' read -r pods; do
    export PODS="$pods"
    check check-signed-image-runs
    [ "$status" -ne 0 ] || { echo "passed with pods: $pods"; return 1; }
    [[ "$output" == *"no Running, ready pod"* ]] || { echo "$pods: $output"; return 1; }
  done <<EOF_CASES
Pending\t$CANDIDATE\tfalse\n
Running\t$CANDIDATE\tfalse\n
Running\t$CANDIDATE\t\n
Running\t$ORIGINAL\ttrue\n
EOF_CASES
}

@test "signed-image-runs fails when admission refuses a new pod with the signed build" {
  export ADMIT_SIGNED=no
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"admission REFUSED a new pod running the signed build"* ]] || false
}

@test "signed-image-runs fails when the registry cannot answer" {
  export REGISTRY_DOWN=yes
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot read the tag list"* ]] || false
}

@test "signed-image-runs fails when the staged images are missing" {
  export STAGED=no
  check check-signed-image-runs
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot read candidate"* ]] || false
}

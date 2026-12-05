#!/usr/bin/env bash
# Passes when Kyverno's admission webhook refuses a pod in the app's namespace
# for each of two unsigned images: the unsigned copy in the lab registry, and
# the app's original image. A policy in Audit, one that excludes the namespace
# or one whose imageReferences miss either image lets that pod through.
set -euo pipefail
. "$(dirname "$0")/../../_lib/workload.sh"
. "$(dirname "$0")/_images.sh"

NS="$WORKLOAD_NAMESPACE"
APP="$WORKLOAD_NAME"

unsigned="$(staged unsigned)"
original="$(staged original)"

if answer="$(admission_probe unsigned-image-probe "$unsigned")"; then
  echo "FAIL: a pod running the unsigned image $unsigned was ADMITTED in $NS." >&2
  tags="$(signature_tags "$APP" || true)"
  case "$tags" in
    *"\"$(sig_tag "$unsigned")\""*)
      echo "      That image has a signature in the lab registry: it was signed, so the" >&2
      echo "      policy is right to admit it. Sign only the build you scanned, then stage" >&2
      echo "      a fresh unsigned copy: labctl scenario up supply-chain-security --force" >&2
      ;;
    *)
      echo "      Nothing refuses unsigned images in this namespace yet. Check, in order:" >&2
      echo "        - the policy exists:      kubectl get clusterpolicy verify-signed-images" >&2
      echo "        - it is in Enforce:       failureAction under spec.rules[].verifyImages[]" >&2
      echo "        - it matches $NS and does not exclude it" >&2
      echo "        - imageReferences covers \"*\", not one registry" >&2
      ;;
  esac
  exit 1
fi
if ! denied_by_kyverno "$answer"; then
  echo "FAIL: the probe for $unsigned did not reach admission, so nothing is proved:" >&2
  printf '      %s\n' "$answer" >&2
  exit 1
fi

if answer="$(admission_probe original-image-probe "$original")"; then
  echo "FAIL: a pod running $original, the app's original unsigned image, was ADMITTED" >&2
  echo "      in $NS. The policy refuses only part of what can run there: its" >&2
  echo "      imageReferences must match every image (\"*\"), not only the lab registry." >&2
  echo "      kubectl get clusterpolicy verify-signed-images -o jsonpath='{.spec.rules[*].verifyImages[*].imageReferences}'" >&2
  exit 1
fi
if ! denied_by_kyverno "$answer"; then
  echo "FAIL: the probe for $original did not reach admission, so nothing is proved:" >&2
  printf '      %s\n' "$answer" >&2
  exit 1
fi

echo "Kyverno refuses unsigned images in $NS: both $unsigned and $original were denied at admission."

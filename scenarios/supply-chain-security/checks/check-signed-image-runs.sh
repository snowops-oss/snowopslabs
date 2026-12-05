#!/usr/bin/env bash
# Passes when the build the scenario staged is signed in the lab registry, the
# app's Deployment runs it by digest, a pod with it is Running and ready, and
# admission still accepts a new pod with it. The last step proves the policy
# trusts the key that signed it, not only that an old pod survived.
set -euo pipefail
. "$(dirname "$0")/../../_lib/workload.sh"
. "$(dirname "$0")/_images.sh"

NS="$WORKLOAD_NAMESPACE"
APP="$WORKLOAD_NAME"

candidate="$(staged candidate)"
in_cluster="$(staged candidate-in-cluster)"

if ! tags="$(signature_tags "$APP")" || [ -z "$tags" ]; then
  echo "FAIL: cannot read the tag list of $APP from the lab registry, so the signature" >&2
  echo "      cannot be confirmed. Check the registry: kubectl -n $REG_NS get pods" >&2
  exit 1
fi
case "$tags" in
  *"\"$(sig_tag "$candidate")\""*) ;;
  *)
    echo "FAIL: $in_cluster has no cosign signature in the lab registry." >&2
    echo "      Sign it with the lab key (see 'labctl scenario info supply-chain-security')," >&2
    echo "      then check: kubectl get --raw /api/v1/namespaces/$REG_NS/services/registry:5000/proxy/v2/$APP/tags/list" >&2
    exit 1
    ;;
esac

images="$(kubectl -n "$NS" get deployment "$APP" -o 'jsonpath={.spec.template.spec.containers[*].image}' 2>/dev/null)" || {
  echo "FAIL: cannot read deployment/$APP in $NS." >&2
  exit 1
}
case " $images " in
  *" $candidate "*) ;;
  *)
    echo "FAIL: deployment/$APP runs '$images', not the signed build $candidate." >&2
    echo "      Point it at the signed digest:" >&2
    echo "        kubectl -n $NS set image deployment/$APP <container>=$candidate" >&2
    exit 1
    ;;
esac

pods="$(kubectl -n "$NS" get pods -o 'jsonpath={range .items[*]}{.status.phase}{"\t"}{.spec.containers[*].image}{"\t"}{.status.containerStatuses[*].ready}{"\n"}{end}' 2>/dev/null)" || {
  echo "FAIL: cannot list pods in $NS." >&2
  exit 1
}
running=0
while IFS="$(printf '\t')" read -r phase pod_images ready; do
  [ "$phase" = "Running" ] || continue
  case " $pod_images " in *" $candidate "*) ;; *) continue ;; esac
  case " $ready " in *" false "* | "  ") continue ;; esac
  running=1
done <<EOF
$pods
EOF
if [ "$running" -ne 1 ]; then
  echo "FAIL: no Running, ready pod in $NS runs $candidate." >&2
  echo "      See why: kubectl -n $NS rollout status deployment/$APP; kubectl -n $NS get events --sort-by=.lastTimestamp | tail" >&2
  exit 1
fi

if ! answer="$(admission_probe signed-image-probe "$candidate")"; then
  echo "FAIL: admission REFUSED a new pod running the signed build $candidate:" >&2
  printf '      %s\n' "$answer" >&2
  echo "      The running pod predates the policy. Check the policy reads the key that" >&2
  echo "      signed it (keys.secret supply-chain/cosign-keys) and that Kyverno's admission" >&2
  echo "      controller is 2/2 ready: kubectl -n kyverno get pods" >&2
  exit 1
fi

echo "The signed build $candidate runs in $NS and admission accepts it."

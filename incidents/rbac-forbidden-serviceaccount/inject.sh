#!/usr/bin/env bash
set -euo pipefail

NS="${TARGET_NAMESPACE:-go-api}"
FAULT="rbac-forbidden-serviceaccount"
# The reporter and its grants take the names a platform team would give them;
# the record below is what marks them as this fault's.
OPS_NS="ops"
BINDING="pod-reporter"
ROLE="pod-reporter"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB="$(cd "$SCRIPT_DIR/../_lib" && pwd)"
# shellcheck source=incidents/_lib/state.sh
. "$LIB/state.sh"
# shellcheck source=incidents/_lib/render.sh
. "$LIB/render.sh"

WAIT_SECONDS="${FAULT_WAIT_SECONDS:-90}"
MON_NS="${MONITORING_NAMESPACE:-monitoring}"

# The reporter runs the lab's pinned kubectl version in an image that has a shell.
KUBECTL_VERSION="$(sed -n 's/^KUBECTL_VERSION=//p' "$SCRIPT_DIR/../../config/versions.env" 2>/dev/null | head -1)"
REPORTER_IMAGE="${REPORTER_IMAGE:-alpine/k8s:$KUBECTL_VERSION}"
if [ -z "${REPORTER_IMAGE#alpine/k8s:}" ]; then
  echo "ERROR: no kubectl version found in config/versions.env to pick the reporter's image." >&2
  echo "  Set REPORTER_IMAGE to an image with a shell and kubectl." >&2
  exit 1
fi

# A binding of this name is the fault's when the record says so, and somebody
# else's when it does not.
SUBJECT="$(kubectl -n "$NS" get rolebinding "$BINDING" -o 'jsonpath={.subjects[0].name}' 2>/dev/null || true)"
RECORDED="$(fault_state_get "$FAULT" namespace)"
if [ -n "$SUBJECT" ]; then
  if [ -z "$RECORDED" ]; then
    echo "ERROR: a RoleBinding named $BINDING already exists in $NS and would be overwritten." >&2
    echo "  Inject into a lab without it, or remove it first: kubectl -n $NS get rolebinding $BINDING -o yaml" >&2
    exit 1
  fi
  if [ "$SUBJECT" = default ]; then
    echo "Fault already injected - nothing to do."
    exit 0
  fi
fi
# resolve.sh deletes the namespace without waiting, so an inject that follows
# it closely finds it Terminating, and objects applied into it are lost.
if [ "$(kubectl get namespace "$OPS_NS" -o 'jsonpath={.status.phase}' 2>/dev/null || true)" = Terminating ]; then
  echo "Waiting for the previous run to finish cleaning up..."
  for _ in $(seq 1 60); do
    kubectl get namespace "$OPS_NS" >/dev/null 2>&1 || break
    sleep 2
  done
  if kubectl get namespace "$OPS_NS" >/dev/null 2>&1; then
    echo "ERROR: namespace $OPS_NS is still being deleted after 120s; try again in a minute." >&2
    exit 1
  fi
fi
if [ "$(kubectl get namespace "$OPS_NS" -o 'jsonpath={.status.phase}' 2>/dev/null || true)" = Active ] &&
  [ -z "$RECORDED" ]; then
  echo "ERROR: a namespace named $OPS_NS already exists and is not this lab's." >&2
  echo "  Inject into a lab without it, or remove it first: kubectl delete namespace $OPS_NS" >&2
  exit 1
fi

fault_state_save "$FAULT" "namespace=$OPS_NS" "appnamespace=$NS" "role=$ROLE" "rolebinding=$BINDING" \
  "serviceaccount=pod-reporter" "subject=pod-reporter"

# Nothing printed here names the fault: the brief is fault.yaml's description
# and the page this arms.
echo "Rolling out the pod reporter to $OPS_NS..."
render_targeted "$SCRIPT_DIR/manifests/reporter.yaml" |
  sed -e "s|\${REPORTER_IMAGE}|$REPORTER_IMAGE|g" | kubectl apply -f - >/dev/null

# Wait until the reporter has reported once, so the grant is broken under a
# workload that was working. FAULT_WAIT_SECONDS=0 skips both waits.
waited=0
while [ "$waited" -lt "$WAIT_SECONDS" ]; do
  case "$(kubectl -n "$OPS_NS" logs deploy/pod-reporter --tail=1 2>/dev/null || true)" in
    *" pods"*) break ;;
  esac
  sleep 3
  waited=$((waited + 3))
done

# Arm the paging rule just before the break so the drill measures real
# detection. Tolerate a missing prometheus operator: the fault still works unpaged.
render_rule "$SCRIPT_DIR/alerts/rule.yaml" | kubectl apply -n "$MON_NS" -f - >/dev/null 2>&1 ||
  echo "Note: alert rule not installed (monitoring stack missing?) - continuing without paging."

echo "Finishing the pod reporter's setup..."
kubectl -n "$NS" patch rolebinding "$BINDING" --type=json -p \
  '[{"op":"replace","path":"/subjects","value":[{"kind":"ServiceAccount","name":"default","namespace":"ops"}]}]' >/dev/null

# Return once the reporter has failed and restarted, so the first status check
# sees it.
waited=0
while [ "$waited" -lt "$WAIT_SECONDS" ]; do
  restarts="$(kubectl -n "$OPS_NS" get pods -l app.kubernetes.io/name=pod-reporter \
    -o 'jsonpath={.items[0].status.containerStatuses[0].restartCount}' 2>/dev/null || true)"
  [ "${restarts:-0}" -lt 1 ] || break
  sleep 3
  waited=$((waited + 3))
done
echo "Done."

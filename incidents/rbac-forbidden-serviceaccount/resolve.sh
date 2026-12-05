#!/usr/bin/env bash
set -euo pipefail

NS="${TARGET_NAMESPACE:-go-api}"
DEPLOY="${TARGET_WORKLOAD:-go-api}"
FAULT="rbac-forbidden-serviceaccount"
MARK="labfault-$FAULT"
MON_NS="${MONITORING_NAMESPACE:-monitoring}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB="$(cd "$SCRIPT_DIR/../_lib" && pwd)"
# shellcheck source=incidents/_lib/state.sh
. "$LIB/state.sh"

OPS_NS="$(fault_state_get "$FAULT" namespace)"
APP_NS="$(fault_state_get "$FAULT" appnamespace)"
APP_NS="${APP_NS:-$NS}"
ROLE="$(fault_state_get "$FAULT" role)"
BINDING="$(fault_state_get "$FAULT" rolebinding)"

# Everything the fault created goes, fixed or not. Objects with no record are
# someone else's and stay.
if [ -n "$OPS_NS" ]; then
  echo "Removing the pod reporter..."
  [ -z "$BINDING" ] || kubectl -n "$APP_NS" delete rolebinding "$BINDING" --ignore-not-found >/dev/null
  [ -z "$ROLE" ] || kubectl -n "$APP_NS" delete role "$ROLE" --ignore-not-found >/dev/null
  # A binding made for the reporter's accounts, cluster-wide or in the app's
  # namespace, outlives their namespace and would grant its next owner the same
  # access.
  # shellcheck disable=SC2016 # the go-template is literal; only the namespace is spliced in
  FOR_OPS='go-template={{range .items}}{{$n := .metadata.name}}{{range .subjects}}{{if and (eq .kind "ServiceAccount") (eq .namespace "'"$OPS_NS"'")}}{{$n}}{{"\n"}}{{end}}{{end}}{{end}}'
  for crb in $(kubectl get clusterrolebinding -o "$FOR_OPS" 2>/dev/null | sort -u || true); do
    kubectl delete clusterrolebinding "$crb" --ignore-not-found >/dev/null || true
  done
  for rb in $(kubectl -n "$APP_NS" get rolebinding -o "$FOR_OPS" 2>/dev/null | sort -u || true); do
    kubectl -n "$APP_NS" delete rolebinding "$rb" --ignore-not-found >/dev/null || true
  done
  kubectl delete namespace "$OPS_NS" --ignore-not-found --wait=false >/dev/null
elif [ -n "$(kubectl -n "$NS" get rolebinding pod-reporter -o name 2>/dev/null || true)" ]; then
  echo "No record that this fault created the pod-reporter RoleBinding - leaving it in place."
fi

fault_state_clear "$FAULT"
# Drop the labfault-* annotations an earlier drill may have left behind.
# shellcheck source=incidents/_lib/marks.sh
. "$LIB/marks.sh"
clear_marks "$NS" "$DEPLOY"
kubectl delete prometheusrule "$MARK" labfault-silent -n "$MON_NS" --ignore-not-found 2>/dev/null || true
echo "Resolved."

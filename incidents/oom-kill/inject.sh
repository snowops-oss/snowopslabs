#!/usr/bin/env bash
set -euo pipefail

NS="${TARGET_NAMESPACE:-go-api}"
DEPLOY="${TARGET_WORKLOAD:-go-api}"
FAULT="oom-kill"
LIB="$(cd "$(dirname "$0")/../_lib" && pwd)"
# shellcheck source=incidents/_lib/state.sh
. "$LIB/state.sh"

VERBOSE=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --verbose) VERBOSE=1 ;;
    *)
      echo "Usage: $0 [--verbose]" >&2
      exit 2
      ;;
  esac
  shift
done

verbose() {
  if [ "$VERBOSE" -eq 1 ]; then
    echo "$1"
  fi
}

# Wall-clock deadline for the whole script. The incident.inject run is
# stopped at 5 minutes, so the default leaves room for the bounded rollback.
# FAULT_WAIT_SECONDS=0 stages the fault without waiting for it to bite.
START="$(date +%s)"
WAIT_SECONDS="${FAULT_WAIT_SECONDS:-210}"
remaining() { echo $((START + WAIT_SECONDS - $(date +%s))); }

# The limit has to sit between what the container needs to start and what it
# reaches under load, and that window differs per workload. It is derived from
# the container's measured use, never from its request, which is often far
# above what it uses.
mem_to_mib() {
  # Kubernetes quantities: "32Mi", "1Gi", "512M", or plain bytes.
  awk -v q="$1" 'BEGIN {
    if (q ~ /Gi$/)      { sub(/Gi$/, "", q); printf "%d", q * 1024 }
    else if (q ~ /Mi$/) { sub(/Mi$/, "", q); printf "%d", q }
    else if (q ~ /G$/)  { sub(/G$/, "", q);  printf "%d", q * 1000000000 / 1048576 }
    else if (q ~ /M$/)  { sub(/M$/, "", q);  printf "%d", q * 1000000 / 1048576 }
    else if (q ~ /^[0-9]+$/) { printf "%d", q / 1048576 }
    else { printf "0" }
  }'
}

# Pod-level `kubectl top`: its third column is memory. The largest of three
# samples is kept, because a pod that has just rolled reports a cold reading.
# `|| true` keeps a missing metrics sample from aborting under pipefail.
USED_MIB=0
for _ in 1 2 3; do
  sample="$(kubectl top pod -n "$NS" --no-headers 2>/dev/null |
    awk -v d="$DEPLOY" '$1 ~ d { print $3; exit }' || true)"
  mib="$(mem_to_mib "${sample:-0}")"
  if [ "${mib:-0}" -gt "$USED_MIB" ]; then
    USED_MIB="$mib"
    USED_RAW="$sample"
  fi
  sleep "${FAULT_SAMPLE_SECONDS:-3}"
done

REQUEST_RAW="$(kubectl -n "$NS" get deploy "$DEPLOY" \
  -o 'jsonpath={.spec.template.spec.containers[0].resources.requests.memory}' 2>/dev/null || true)"
REQUEST_MIB="$(mem_to_mib "${REQUEST_RAW:-0}")"

if [ "${USED_MIB:-0}" -ge 2 ]; then
  DERIVED_LIMIT_MIB=$((USED_MIB * 3))
  BASIS="its resting working set of ${USED_RAW:-unknown}"
elif [ "${REQUEST_MIB:-0}" -ge 8 ]; then
  # metrics-server is not answering. Fall back to the declared request, and let
  # the wait for the first OOMKill below report it if this misses.
  DERIVED_LIMIT_MIB=$((REQUEST_MIB / 4))
  BASIS="its declared request of ${REQUEST_RAW} (no metrics available)"
else
  DERIVED_LIMIT_MIB=12
  BASIS="a default calibrated for a small Go service"
fi
# A pod that has just rolled can report a cold reading of 1 or 2 MiB. Below the
# floor a container is killed while it starts instead of under load.
MIN_LIMIT_MIB=12
[ "$DERIVED_LIMIT_MIB" -ge "$MIN_LIMIT_MIB" ] || DERIVED_LIMIT_MIB="$MIN_LIMIT_MIB"
LIMIT_MIB="${DERIVED_LIMIT_MIB}"
verbose "Sizing the change from ${BASIS}."

# The record says which limit the fault last applied. The fault is live only
# while the Deployment still has that limit; a record left after a hand fix
# does not stop a new inject.
CURRENT_LIMIT="$(kubectl -n "$NS" get deploy "$DEPLOY" -o 'jsonpath={.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || true)"
RECORDED_LIMIT="$(fault_state_get "$FAULT" fault-limit)"
if [ -n "$RECORDED_LIMIT" ] && [ "$CURRENT_LIMIT" = "$RECORDED_LIMIT" ]; then
  echo "Fault already injected - nothing to do."
  exit 0
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Arm the paging rule first so the on-call drill measures real detection.
# Tolerate a missing prometheus operator - the fault still works unpaged.
MON_NS="${MONITORING_NAMESPACE:-monitoring}"
# shellcheck source=incidents/_lib/render.sh
. "$LIB/render.sh"
render_rule "$SCRIPT_DIR/alerts/rule.yaml" | kubectl apply -n "$MON_NS" -f - 2>/dev/null ||
  echo "Note: alert rule not installed (monitoring stack missing?) - continuing without paging."

# A literal "0" means the same as unset here, and it is a state an older resolve
# could leave behind. Recording it verbatim would tell the next resolve to put
# "0" back, so normalise it now.
none_if_unset() {
  case "${1:-}" in
    "" | 0) echo "none" ;;
    *) echo "$1" ;;
  esac
}

ORIG_LIMIT="$(kubectl -n "$NS" get deploy "$DEPLOY" -o 'jsonpath={.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || true)"
ORIG_REQUEST="$(kubectl -n "$NS" get deploy "$DEPLOY" -o 'jsonpath={.spec.template.spec.containers[0].resources.requests.memory}' 2>/dev/null || true)"

# Nothing printed here names the fault: the brief is fault.yaml's description
# and the page this armed.
echo "Applying a change to the workload..."
ORIG_LIMIT="$(none_if_unset "$ORIG_LIMIT")"
ORIG_REQUEST="$(none_if_unset "$ORIG_REQUEST")"

apply_limit() {
  fault_state_save "$FAULT" \
    "original-limit=$ORIG_LIMIT" "original-request=$ORIG_REQUEST" "fault-limit=${1}Mi"
  kubectl -n "$NS" set resources "deploy/$DEPLOY" \
    --limits="memory=${1}Mi" --requests="memory=$((${1} / 2))Mi" >/dev/null

  # The new pod is judged only once it is up, so a kill during startup is not
  # mistaken for the fault biting under load. Bounded by the deadline.
  left="$(remaining)"
  [ "$left" -lt 90 ] || left=90
  [ "$left" -gt 0 ] || return 0
  kubectl -n "$NS" rollout status "deploy/$DEPLOY" --timeout="${left}s" >/dev/null 2>&1 || true
}

apply_limit "$LIMIT_MIB"

# The steady profile requests the target as given. The write profile posts to
# /echo, which only echo-server serves: against any other workload every request
# is a 404, so its logs and the request dashboards show failures the fault did
# not cause, before it bites and after it is fixed.
#
# The generator is a Job that pulls the k6 image. A cluster with no registry
# route, or no copy of the image, leaves that pod Pending, and the requests are
# then sent from this machine through the API server instead.
TRAFFIC_NS="${TRAFFIC_NAMESPACE:-traffic}"
generator_running() {
  [ "$(kubectl -n "$TRAFFIC_NS" get pods -l app=traffic-k6 \
    -o 'jsonpath={.items[*].status.phase}' 2>/dev/null || true)" = "Running" ]
}

echo "Driving allocation with the k6 traffic generator..."
if TRAFFIC_PROFILE=steady \
  TRAFFIC_TARGET="http://$DEPLOY.$NS.svc.cluster.local:8080/" \
  TRAFFIC_RPS="${FAULT_RPS:-60}" \
  TRAFFIC_DURATION="${FAULT_DURATION:-30m}" \
  bash "$PROJECT_ROOT/src/services/traffic/start.sh" && generator_running; then
  :
else
  echo "The traffic generator could not start here. Sending the requests from this machine instead..."
  bash "$PROJECT_ROOT/src/services/traffic/stop.sh" >/dev/null 2>&1 || true
  # shellcheck source=incidents/_lib/load.sh
  . "$LIB/load.sh"
  load_start "$FAULT" "$NS" "$DEPLOY" / "${FAULT_LOAD_WORKERS:-4}" ||
    echo "Could not send load either; the change may not take effect." >&2
fi

# The script returns only once a pod has been OOM-killed, so the detection
# check never runs in the gap between the limit change and the first kill.
POLL_SECONDS=5

if [ "$WAIT_SECONDS" -le 0 ]; then
  echo "Applied the change and started traffic; not waiting for it to take effect."
  exit 0
fi

# Pods already showing an OOMKill from an earlier drill do not count. A runtime
# that cannot attribute the kill to the kernel reports reason Error with exit
# code 137 (SIGKILL), which counts as well.
oomkilled_pods() {
  kubectl -n "$NS" get pods \
    -o 'jsonpath={range .items[*]}{.metadata.name}{"="}{.status.containerStatuses[0].lastState.terminated.reason}{":"}{.status.containerStatuses[0].lastState.terminated.exitCode}{"\n"}{end}' \
    2>/dev/null | grep -E '=OOMKilled:|:137$' | cut -d= -f1 | sort || true
}
ALREADY=" $(oomkilled_pods | tr '\n' ' ') "

new_oomkill() {
  oomkilled_pods | while read -r pod; do
    [ -n "${pod:-}" ] || continue
    case "$ALREADY" in
      *" $pod "*) ;;
      *)
        echo "$pod"
        break
        ;;
    esac
  done
}

# A limit that has not bitten after a round is too generous, so it is halved
# and the next round starts with a fresh pod.
echo "Waiting up to $(remaining)s for the change to take effect..."
ROUND_SECONDS="${FAULT_ROUND_SECONDS:-45}"
round_start="$(date +%s)"

while [ "$(remaining)" -gt 0 ]; do
  if [ -n "$(new_oomkill)" ]; then
    echo "Done."
    exit 0
  fi
  sleep "$POLL_SECONDS"

  if [ $(($(date +%s) - round_start)) -ge "$ROUND_SECONDS" ] && [ "$LIMIT_MIB" -gt "$MIN_LIMIT_MIB" ]; then
    LIMIT_MIB=$((LIMIT_MIB / 2))
    [ "$LIMIT_MIB" -ge "$MIN_LIMIT_MIB" ] || LIMIT_MIB="$MIN_LIMIT_MIB"
    verbose "Still healthy - tightening to ${LIMIT_MIB}Mi."
    apply_limit "$LIMIT_MIB"
    round_start="$(date +%s)"
  fi
done

# Nothing bit in time: undo everything so the lab is not left half changed.
echo "Nothing happened in ${WAIT_SECONDS}s. Putting the workload back..." >&2
ROLLOUT_TIMEOUT_SECONDS=60 bash "$SCRIPT_DIR/resolve.sh" >/dev/null 2>&1 || true
echo "The lab is back as it was. Check that the workload is serving traffic and try again:" >&2
echo "  labctl traffic status" >&2
exit 1

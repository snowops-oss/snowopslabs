#!/usr/bin/env bash
# Sends steady requests to a Service from this machine, for a fault that needs
# load when the lab's in-cluster traffic generator cannot run (its image cannot
# be pulled, or the cluster has no route to a registry).
#
# Sourced, not executed:
#   . "$(cd "$(dirname "$0")/../_lib" && pwd)/load.sh"
#
# The requests go through the API server's service proxy, so they need no
# ingress and no port on this machine, and they keep reaching a Service whose
# pod was just restarted.

# load_dir - where running loads leave their marker files.
load_dir() {
  printf '%s' "${LAB_STATE_DIR:-${SNOWOPS_HOME:-$HOME/.snowops}/state/${CLUSTER_NAME:-snowops}}/incident-load"
}

# load_start <name> <namespace> <service> <path> [workers] - start the load and
# return at once. A marker file holds a token the loop checks before each
# request, so a restart or load_stop ends the old loop on its next pass and
# never kills a process by number. The loop also ends by itself after
# FAULT_LOAD_SECONDS (30 minutes), so an abandoned drill leaves nothing running.
load_start() {
  local dir port token lib
  lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  port="$(kubectl -n "$2" get svc "$3" -o 'jsonpath={.spec.ports[0].port}' 2>/dev/null || true)"
  if [ -z "$port" ]; then
    echo "Service $2/$3 not found, or it has no port: cannot send load to it." >&2
    return 1
  fi
  dir="$(load_dir)"
  mkdir -p "$dir"
  token="$$.$(date +%s).$RANDOM"
  printf '%s' "$token" >"$dir/$1.run"
  nohup bash "$lib/load-loop.sh" "$dir/$1.run" "$token" "$2" "$3" "$port" "$4" "${5:-4}" \
    >/dev/null 2>&1 </dev/null &
  printf '%s' "$!" >"$dir/$1.pid"
}

# load_stop <name> - end a load started by load_start, and wait a few seconds
# for its last request to finish. It is safe to call when none is running.
load_stop() {
  local dir pid i
  dir="$(load_dir)"
  rm -f "$dir/$1.run"
  [ -f "$dir/$1.pid" ] || return 0
  pid="$(cat "$dir/$1.pid" 2>/dev/null || true)"
  i=0
  while [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && [ "$i" -lt "${LOAD_STOP_WAIT_SECONDS:-10}" ]; do
    sleep 1
    i=$((i + 1))
  done
  rm -f "$dir/$1.pid"
}

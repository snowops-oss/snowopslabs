#!/usr/bin/env bash
# Passes (exit 0) when the fault is resolved: nothing in the namespace is
# black-holing ingress to the workload, and the workload answers again: through
# the ingress when the cluster has one, through the API server's service proxy
# when it does not.
#
# An HTTP probe alone is not enough. The ingress controller holds a keep-alive
# pool to the backend, and a NetworkPolicy only governs NEW connections - so the
# probe can return 200 over a connection established before the policy landed,
# while every fresh connection is refused. That is exactly how this fault used
# to report itself resolved the moment it was injected. Grade the policy, and
# use the probe to prove the traffic really flows.
set -euo pipefail

NS="${TARGET_NAMESPACE:-go-api}"
DEPLOY="${TARGET_WORKLOAD:-go-api}"
# shellcheck source=incidents/_lib/probe.sh
. "$(cd "$(dirname "$0")/../../_lib" && pwd)/probe.sh"
# INGRESS_URL_SUFFIX keeps the ingress port when it is not 80.
SUFFIX="${INGRESS_URL_SUFFIX:-${DOMAIN_SUFFIX:-${CLUSTER_NAME:-snowops}.localhost}}"

# Look for the fault's OWN policy, by its name, rather than for any deny-all.
# A namespace-wide deny baseline with targeted allows beside it is the pattern
# the security-compliance scenario teaches and production uses - flagging every
# empty-ingress policy would make this incident unresolvable whenever that
# scenario is active, which is a legitimate thing for a learner to have running.
#
# A policy that lists no ingress peers admits nobody, and no other policy can
# rescue the traffic it does not name, because ingress rules are a union of what
# the policies allow: adding a permissive policy beside this one restores the
# service while leaving the trap in place for whoever removes that policy next.
POLICY="default-deny-ingress"

# A failed query is not "no policy": without the list nothing says whether the
# fault's policy is still there.
if ! POLICIES="$(kubectl -n "$NS" get networkpolicy \
  -o 'jsonpath={range .items[*]}{.metadata.name}{"|"}{.spec.policyTypes}{"|"}{.spec.ingress}{"\n"}{end}' 2>/dev/null)"; then
  echo "FAIL: could not list the NetworkPolicies in ${NS}." >&2
  echo "  Is the cluster reachable? kubectl -n ${NS} get networkpolicy" >&2
  exit 1
fi
DENYING="$(printf '%s\n' "$POLICIES" |
  awk -F'|' -v p="$POLICY" '$1 == p && $2 ~ /Ingress/ && ($3 == "" || $3 == "[]") { print "    " $1 }')"

if [ -n "$DENYING" ]; then
  echo "FAIL: a NetworkPolicy in ${NS} admits no ingress traffic at all:" >&2
  printf '%s\n' "$DENYING" >&2
  echo "  Stuck? 'labctl incident hint' walks you in." >&2
  exit 1
fi

# The probe goes through the ingress when the cluster has a controller, so a
# policy that admits everything but the ingress is still caught. Without one
# the API server's service proxy asks the Service the same question.
if ingress_present; then
  WHERE="http://${DEPLOY}.${SUFFIX}/health"
  VIA="the ingress"
  # curl prints 000 itself when it cannot connect, so a failure needs no fallback.
  CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$WHERE" || true)"
  DETAIL=""
  RETRY="The ingress controller may still be retrying failed connections - try again shortly."
else
  WHERE="the service proxy for $NS/$DEPLOY (/health)"
  VIA="the API server's service proxy"
  RETRY="New connections can take a few seconds to be admitted - try again shortly."
  if DETAIL="$(service_proxy_get "$NS" "$DEPLOY" /health 2>&1 >/dev/null)"; then CODE=200; else CODE=000; fi
fi
if [ "$CODE" != "200" ]; then
  echo "FAIL: no policy is blocking ingress, but ${WHERE} returned ${CODE}." >&2
  [ -z "$DETAIL" ] || echo "  $DETAIL" >&2
  echo "  $RETRY" >&2
  exit 1
fi

echo "OK: nothing is blocking ingress to ${NS}/${DEPLOY}, and it answers 200 through ${VIA}."

#!/usr/bin/env bash
# Passes when a ClusterPolicy has a verifyImages rule that enforces in the
# app's namespace: its failure action is Enforce, it matches the namespace
# (or every namespace), nothing excludes the namespace, and no override
# turns it back to Audit there.
#
# A rule's own verifyImages[].failureAction wins over the policy-wide
# spec.validationFailureAction, which the API server defaults to Audit.
set -euo pipefail
. "$(dirname "$0")/../../_lib/workload.sh"

NS="$WORKLOAD_NAMESPACE"

policies="$(kubectl get clusterpolicies -o 'jsonpath={range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null)" || {
  echo "FAIL: cannot list Kyverno ClusterPolicies. Is Kyverno installed and the cluster reachable?" >&2
  echo "      kubectl -n kyverno get pods" >&2
  exit 1
}

found=""
problems=""
note() {
  problems="$problems
      - $1"
}

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# names_ns <json-list> succeeds when a namespaces list names NS or "*".
names_ns() {
  case "$1" in
    *"\"$NS\""* | *'"*"'*) return 0 ;;
    *) return 1 ;;
  esac
}

RULE_FIELDS='{range .spec.rules[*]}{.name}{"|"}{.verifyImages[*].failureAction}{"|"}{.match.any[*].resources.namespaces}{.match.all[*].resources.namespaces}{.match.resources.namespaces}{"|"}{.exclude.any[*].resources.namespaces}{.exclude.all[*].resources.namespaces}{.exclude.resources.namespaces}{"|"}{.verifyImages[*].imageReferences}{"\n"}{end}'

for p in $policies; do
  spec_action="$(kubectl get clusterpolicy "$p" -o 'jsonpath={.spec.validationFailureAction}' 2>/dev/null)" || {
    echo "FAIL: cannot read ClusterPolicy $p." >&2
    exit 1
  }
  overrides="$(kubectl get clusterpolicy "$p" -o 'jsonpath={.spec.validationFailureActionOverrides}' 2>/dev/null || true)"
  rules="$(kubectl get clusterpolicy "$p" -o "jsonpath=$RULE_FIELDS" 2>/dev/null)" || {
    echo "FAIL: cannot read the rules of ClusterPolicy $p." >&2
    exit 1
  }
  while IFS='|' read -r rule action match exclude refs; do
    # A rule without a verifyImages block has no image references.
    [ -n "$rule" ] && [ -n "$refs" ] || continue
    effective="$(lower "${action:-${spec_action:-Audit}}")"
    where="ClusterPolicy $p, rule $rule"
    if [ "$effective" != "enforce" ]; then
      note "$where is in Audit: violations are reported, nothing is refused."
      continue
    fi
    if [ -n "$match" ] && ! names_ns "$match"; then
      note "$where matches namespaces $match, not $NS."
      continue
    fi
    if [ -n "$exclude" ] && names_ns "$exclude"; then
      note "$where excludes $NS ($exclude)."
      continue
    fi
    if [ -z "$action" ] && names_ns "$overrides"; then
      case "$(lower "$overrides")" in
        *'"action":"audit"'*)
          note "$where is overridden to Audit for $NS by spec.validationFailureActionOverrides."
          continue
          ;;
      esac
    fi
    found="$where"
  done <<EOF
$rules
EOF
done

if [ -n "$found" ]; then
  echo "$found enforces image signatures in $NS."
  exit 0
fi

if [ -z "$problems" ]; then
  echo "FAIL: no ClusterPolicy has a verifyImages rule. Apply the policy snippet from" >&2
  echo "      'labctl scenario info supply-chain-security', in Audit first." >&2
  exit 1
fi
echo "FAIL: no verifyImages rule enforces signatures in $NS:$problems" >&2
echo "      Promote the rule once the signed build runs:" >&2
echo "        kubectl patch clusterpolicy verify-signed-images --type=json \\" >&2
echo "          -p '[{\"op\":\"replace\",\"path\":\"/spec/rules/0/verifyImages/0/failureAction\",\"value\":\"Enforce\"}]'" >&2
exit 1

#!/usr/bin/env bash
# Shared by the supply-chain-security checks: the image references the
# scenario staged, and an admission probe that runs the full webhook chain
# without creating anything.

REG_NS="supply-chain"
STATE="supply-chain-images"

# staged <key> prints one reference from the supply-chain-images ConfigMap, or
# fails naming the command that writes it again.
staged() {
  local value
  value="$(kubectl -n "$REG_NS" get configmap "$STATE" -o "jsonpath={.data.$1}" 2>/dev/null)" || value=""
  if [ -z "$value" ]; then
    echo "FAIL: cannot read $1 from configmap/$STATE in $REG_NS, so there is no image to test." >&2
    echo "      Stage the images again: labctl scenario up supply-chain-security --force" >&2
    return 1
  fi
  printf '%s' "$value"
}

# signature_tags <repository> prints the registry's tag list for a repository
# in the lab registry, read through the API server's service proxy.
signature_tags() {
  kubectl get --raw "/api/v1/namespaces/$REG_NS/services/registry:5000/proxy/v2/$1/tags/list" 2>/dev/null
}

# sig_tag <reference> prints the tag cosign stores a signature under for the
# reference's digest: sha256:<hex> becomes sha256-<hex>.sig.
sig_tag() {
  local digest="${1##*@}"
  printf 'sha256-%s.sig' "${digest#sha256:}"
}

# admission_probe <pod-name> <image> creates a pod with --dry-run=server in the
# workload namespace and prints what the API server answered. The pod is
# non-root with limits, so a Pod Security policy has nothing to refuse.
admission_probe() {
  kubectl create -n "$WORKLOAD_NAMESPACE" --dry-run=server -f - 2>&1 <<POD
apiVersion: v1
kind: Pod
metadata:
  name: $1
spec:
  restartPolicy: Never
  containers:
    - name: probe
      image: $2
      securityContext:
        runAsNonRoot: true
        runAsUser: 65534
        allowPrivilegeEscalation: false
      resources:
        limits:
          cpu: 50m
          memory: 32Mi
POD
}

# denied_by_kyverno <answer> succeeds when the answer is a Kyverno webhook
# refusing the request, not a connection or validation error.
denied_by_kyverno() {
  case "$1" in
    *"denied the request"*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *kyverno*) return 0 ;;
    *) return 1 ;;
  esac
}

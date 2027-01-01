#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

# Remove Velero and its CRDs. Idempotent. The backups stay in the bucket: a
# Velero installed again on the same store lists them within a minute.

NAMESPACE="velero"
RELEASE="velero"

echo "Uninstalling Velero..."

# A restore carries a finalizer that only the running server takes off, so these
# objects go before the server does.
if kubectl get crd restores.velero.io >/dev/null 2>&1; then
  for kind in restores podvolumerestores podvolumebackups; do
    kubectl delete "${kind}.velero.io" --all -n "$NAMESPACE" --ignore-not-found --timeout=60s || true
  done
fi

if helm status "$RELEASE" -n "$NAMESPACE" >/dev/null 2>&1; then
  helm uninstall "$RELEASE" -n "$NAMESPACE"
fi

# Helm leaves CRDs behind.
{ kubectl get crd -o name 2>/dev/null || true; } | { grep '\.velero\.io$' || true; } |
  while read -r crd; do
    kubectl delete "$crd" --ignore-not-found --timeout=60s || true
  done

if kubectl get namespace "$NAMESPACE" >/dev/null 2>&1; then
  kubectl delete namespace "$NAMESPACE" --timeout=60s || true
fi

echo ""
echo "Velero uninstalled. Its backups are still in the store:"
echo "  labctl platform down storage/seaweedfs removes them too."

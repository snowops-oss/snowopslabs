#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

# Remove SeaweedFS, its volume and everything stored in it. Idempotent.

NAMESPACE="seaweedfs"
RELEASE="seaweedfs"

echo "Uninstalling SeaweedFS..."

if helm status "$RELEASE" -n "$NAMESPACE" >/dev/null 2>&1; then
  helm uninstall "$RELEASE" -n "$NAMESPACE"
fi

# The namespace holds the access key and the volume claim, which Helm keeps.
if kubectl get namespace "$NAMESPACE" >/dev/null 2>&1; then
  kubectl delete namespace "$NAMESPACE" --timeout=60s || true
fi

echo ""
echo "SeaweedFS uninstalled, and the data in its buckets with it."

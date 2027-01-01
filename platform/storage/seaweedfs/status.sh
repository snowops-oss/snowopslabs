#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

NAMESPACE="seaweedfs"

echo "=== SeaweedFS Status ==="
echo ""

if ! kubectl get namespace "$NAMESPACE" >/dev/null 2>&1; then
  echo "SeaweedFS is not installed (namespace $NAMESPACE not found)"
  exit 0
fi

echo "Pods:"
kubectl get pods -n "$NAMESPACE" -o wide 2>/dev/null || echo "  No pods found"
echo ""

echo "Volume:"
kubectl get pvc -n "$NAMESPACE" 2>/dev/null || echo "  No volume claim found"
echo ""

echo "Buckets:"
kubectl exec -n "$NAMESPACE" deployment/seaweedfs-all-in-one -- \
  sh -c 'echo s3.bucket.list | weed shell 2>/dev/null' 2>/dev/null || echo "  The store does not answer"

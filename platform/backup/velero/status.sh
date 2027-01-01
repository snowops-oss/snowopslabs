#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

NAMESPACE="velero"

echo "=== Velero Status ==="
echo ""

if ! kubectl get namespace "$NAMESPACE" >/dev/null 2>&1; then
  echo "Velero is not installed (namespace $NAMESPACE not found)"
  exit 0
fi

echo "Pods:"
kubectl get pods -n "$NAMESPACE" -o wide 2>/dev/null || echo "  No pods found"
echo ""

echo "Backup location:"
kubectl get backupstoragelocations.velero.io -n "$NAMESPACE" 2>/dev/null || echo "  No backup location found"
echo ""

echo "Backups:"
kubectl get backups.velero.io -n "$NAMESPACE" \
  -o custom-columns='NAME:.metadata.name,PHASE:.status.phase,STARTED:.status.startTimestamp,EXPIRES:.status.expiration' \
  2>/dev/null || echo "  No backups found"
echo ""

echo "Restores:"
kubectl get restores.velero.io -n "$NAMESPACE" \
  -o custom-columns='NAME:.metadata.name,BACKUP:.spec.backupName,PHASE:.status.phase' \
  2>/dev/null || echo "  No restores found"

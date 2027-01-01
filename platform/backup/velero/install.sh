#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

# Velero: backs up namespaces, objects and volume data, to a bucket in the lab's
# own S3 store. Portable + idempotent.
#
# Config (env, with defaults - scripts never source .env themselves):
#   VELERO_CHART_VERSION   pinned velero chart version (config/versions.env)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
NAMESPACE="velero"
RELEASE="velero"
STORE_NAMESPACE="seaweedfs"
BUCKET="velero"
CHART_VERSION="${VELERO_CHART_VERSION:-12.2.6}"
# shellcheck source=../../_lib/helm.sh
. "$(cd "$SCRIPT_DIR/../.." && pwd)/_lib/helm.sh"

if ! kubectl get secret seaweedfs-s3 -n "$STORE_NAMESPACE" >/dev/null 2>&1; then
  echo "ERROR: Velero needs the lab's S3 store to keep its backups in, and it is not installed." >&2
  echo "  Install it first: labctl platform up storage/seaweedfs" >&2
  exit 1
fi

echo "Installing Velero (chart ${CHART_VERSION}, namespace=${NAMESPACE})..."

helm repo add vmware-tanzu https://vmware-tanzu.github.io/helm-charts --force-update
helm repo update vmware-tanzu

# weed shell exits 0 whatever its commands did, so the bucket is looked up
# again. Making one that exists changes nothing.
store_shell() {
  kubectl exec -n "$STORE_NAMESPACE" deployment/seaweedfs-all-in-one -- \
    sh -c "echo '$1' | weed shell 2>/dev/null"
}
echo "Making the bucket '${BUCKET}'..."
store_shell "s3.bucket.create -name ${BUCKET}" >/dev/null || true
buckets="$(store_shell "s3.bucket.list" || true)"
if ! awk -v b="$BUCKET" '$1 == b { found = 1 } END { exit !found }' <<<"$buckets"; then
  echo "ERROR: the S3 store has no bucket '${BUCKET}', and did not make one." >&2
  echo "  Look at the store: labctl platform status storage/seaweedfs" >&2
  exit 1
fi

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Velero reads the store's access key from a file in the AWS format. kubectl
# decodes it, because base64's own flag for that differs between systems.
store_key() {
  kubectl get secret seaweedfs-s3 -n "$STORE_NAMESPACE" -o "go-template={{index .data \"$1\" | base64decode}}"
}
access_key="$(store_key access-key)"
secret_key="$(store_key secret-key)"
kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: velero-s3
  namespace: ${NAMESPACE}
stringData:
  cloud: |
    [default]
    aws_access_key_id=${access_key}
    aws_secret_access_key=${secret_key}
EOF

# helm upgrade never updates CRDs, so an upgrade applies the pinned chart's CRDs
# first. A first install leaves them to Helm, whose own CRD install conflicts
# with fields applied here.
if helm status "$RELEASE" -n "$NAMESPACE" >/dev/null 2>&1; then
  echo "Applying the CRDs of chart ${CHART_VERSION} (helm upgrade does not update CRDs)..."
  helm show crds vmware-tanzu/velero --version "$CHART_VERSION" |
    kubectl apply --server-side --force-conflicts -f -
fi

helm_upgrade_install "$RELEASE" "$NAMESPACE" vmware-tanzu/velero \
  --version "$CHART_VERSION" \
  --namespace "$NAMESPACE" \
  -f "$SCRIPT_DIR/values.yaml" \
  --wait --timeout 5m

echo "Waiting for Velero to reach its bucket..."
kubectl rollout status deployment/velero -n "$NAMESPACE" --timeout=180s
kubectl rollout status daemonset/node-agent -n "$NAMESPACE" --timeout=180s
kubectl wait backupstoragelocation/default -n "$NAMESPACE" \
  --for=jsonpath='{.status.phase}'=Available --timeout=180s

echo ""
echo "Velero installed successfully."
echo "    Backups go to the bucket '${BUCKET}' of the store in namespace '${STORE_NAMESPACE}'"
echo "    Its command line is in its pods, so there is nothing to install on your machine:"
echo "      kubectl -n ${NAMESPACE} exec deploy/velero -- /velero backup get"

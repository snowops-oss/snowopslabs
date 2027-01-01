#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

# SeaweedFS: an S3-compatible object store in one pod, for components that keep
# their data in a bucket. Portable + idempotent.
#
# Config (env, with defaults - scripts never source .env themselves):
#   SEAWEEDFS_CHART_VERSION   pinned seaweedfs chart version (config/versions.env)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
NAMESPACE="seaweedfs"
RELEASE="seaweedfs"
SECRET="seaweedfs-s3"
CHART_VERSION="${SEAWEEDFS_CHART_VERSION:-4.60.0}"
# shellcheck source=../../_lib/helm.sh
. "$(cd "$SCRIPT_DIR/../.." && pwd)/_lib/helm.sh"

echo "Installing SeaweedFS ${CHART_VERSION} (namespace=${NAMESPACE})..."

helm repo add seaweedfs https://seaweedfs.github.io/seaweedfs/helm --force-update
helm repo update seaweedfs

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# The access key is made once. A second install keeps it, because whatever
# stores data here already holds a copy.
if ! kubectl get secret "$SECRET" -n "$NAMESPACE" >/dev/null 2>&1; then
  echo "Making the store's access key..."
  random_hex() { head -c "$1" /dev/urandom | od -An -tx1 | tr -d ' \n'; }
  access_key="lab$(random_hex 8)"
  secret_key="$(random_hex 20)"
  kubectl create -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ${SECRET}
  namespace: ${NAMESPACE}
stringData:
  access-key: ${access_key}
  secret-key: ${secret_key}
  seaweedfs_s3_config: |
    {"identities": [{"name": "lab",
      "credentials": [{"accessKey": "${access_key}", "secretKey": "${secret_key}"}],
      "actions": ["Admin", "Read", "Write", "List", "Tagging"]}]}
EOF
fi

helm_upgrade_install "$RELEASE" "$NAMESPACE" seaweedfs/seaweedfs \
  --version "$CHART_VERSION" \
  --namespace "$NAMESPACE" \
  -f "$SCRIPT_DIR/values.yaml" \
  --wait --timeout 5m

echo "Waiting for the store to be ready..."
kubectl rollout status deployment/seaweedfs-all-in-one -n "$NAMESPACE" --timeout=180s

echo ""
echo "SeaweedFS installed successfully."
echo "    S3 endpoint (in-cluster): http://seaweedfs-all-in-one.${NAMESPACE}.svc:8333"
echo "    Access key: secret '${SECRET}' in namespace '${NAMESPACE}' (keys: access-key, secret-key)"

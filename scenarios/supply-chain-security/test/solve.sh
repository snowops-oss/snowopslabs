#!/bin/sh
# The drill a learner walks, for the cluster suite: scan the staged build with
# Trivy, make a cosign key pair in the lab and sign the build, apply the
# verifyImages policy in Audit, move the app to the signed digest, then
# promote the policy to Enforce.
set -eu
. "$PROJECT_ROOT/src/test/cluster/solve-lib.sh"
ns="$WORKLOAD_NAMESPACE"
app="$WORKLOAD_NAME"
cosign_image="ghcr.io/sigstore/cosign/cosign:v2.4.1"
sa='{"spec":{"serviceAccountName":"cosign"}}'

staged() {
  kubectl -n supply-chain get configmap supply-chain-images -o "jsonpath={.data.$1}"
}

render supply-chain-security manifests/trivy-scan-job.yaml | kubectl apply -f -
kubectl -n supply-chain wait job/trivy-scan --for=condition=Complete --timeout=600s

if ! kubectl -n supply-chain get secret cosign-keys >/dev/null 2>&1; then
  kubectl -n supply-chain run cosign-keygen --rm -i --restart=Never --image="$cosign_image" \
    --env=COSIGN_PASSWORD=lab-signing --overrides="$sa" \
    -- generate-key-pair k8s://supply-chain/cosign-keys
fi
kubectl -n supply-chain run cosign-sign --rm -i --restart=Never --image="$cosign_image" \
  --env=COSIGN_PASSWORD=lab-signing --overrides="$sa" \
  -- sign --key k8s://supply-chain/cosign-keys --allow-http-registry --allow-insecure-registry \
  --tlog-upload=false --yes "$(staged candidate-in-cluster)"

render supply-chain-security manifests/verify-images-policy.yaml | kubectl apply -f -
kubectl wait clusterpolicy/verify-signed-images --for=condition=Ready --timeout=120s

container=$(kubectl -n "$ns" get deployment "$app" -o 'jsonpath={.spec.template.spec.containers[0].name}')
kubectl -n "$ns" set image "deployment/$app" "$container=$(staged candidate)"
kubectl -n "$ns" rollout status "deployment/$app" --timeout=180s

kubectl patch clusterpolicy verify-signed-images --type=json \
  -p '[{"op":"replace","path":"/spec/rules/0/verifyImages/0/failureAction","value":"Enforce"}]'

#!/usr/bin/env bash
# Pushes the bound app's image into the lab registry twice, as the build the
# learner signs and as an unsigned copy with a different digest, and records
# both references in the supply-chain-images ConfigMap for the checks.
#
# The image exists only in the local Docker daemon and on the nodes, so it is
# streamed into a short-lived skopeo pod in the cluster, which pushes it to the
# registry by its cluster DNS name.
set -euo pipefail
. "$(dirname "$0")/../../_lib/workload.sh"

NS="$WORKLOAD_NAMESPACE"
APP="$WORKLOAD_NAME"
REG_NS="supply-chain"
STATE="supply-chain-images"
BASELINE="supply-chain-baseline"
IN_CLUSTER="registry.supply-chain.svc.cluster.local:5000"
NODE_REF="localhost:30500"
LOADER="image-loader"
SKOPEO_IMAGE="${SKOPEO_IMAGE:-quay.io/skopeo/stable:v1.16.1}"

if ! kubectl -n "$NS" get deployment "$APP" >/dev/null 2>&1; then
  echo "ERROR: deployment/$APP is not in namespace $NS, so there is no image to sign." >&2
  echo "       Deploy it first: labctl app deploy $APP" >&2
  exit 1
fi

# The image the app runs before the scenario, recorded once so a re-activation
# after the learner switched to the signed build still restores the original.
original="$(kubectl -n "$NS" get configmap "$BASELINE" -o 'jsonpath={.data.image}' 2>/dev/null || true)"
if [ -z "$original" ]; then
  container="$(kubectl -n "$NS" get deployment "$APP" -o 'jsonpath={.spec.template.spec.containers[0].name}')"
  original="$(kubectl -n "$NS" get deployment "$APP" -o 'jsonpath={.spec.template.spec.containers[0].image}')"
  if [ -z "$container" ] || [ -z "$original" ]; then
    echo "ERROR: could not read the container image of deployment/$APP." >&2
    exit 1
  fi
  kubectl -n "$NS" create configmap "$BASELINE" \
    --from-literal=container="$container" --from-literal=image="$original" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  echo "Recorded $APP's image so teardown can restore it: $original"
fi

case "$original" in
  "$NODE_REF"/*)
    echo "ERROR: the recorded image $original is already from the lab registry." >&2
    echo "       Restore the app's own image and activate again:" >&2
    echo "         kubectl -n $NS delete configmap $BASELINE && labctl app deploy $APP" >&2
    exit 1
    ;;
esac

if ! docker image inspect "$original" >/dev/null 2>&1; then
  echo "ERROR: $original is not in the local Docker daemon, so it cannot be pushed." >&2
  echo "       Build it again: labctl app build $APP" >&2
  exit 1
fi

name="${original##*/}"
tag="latest"
case "$name" in
  *@*) name="${name%%@*}" ;;
  *:*) tag="${name##*:}" ;;
esac

kubectl -n "$REG_NS" rollout status deployment/registry --timeout=180s >/dev/null

cleanup() {
  kubectl -n "$REG_NS" delete pod "$LOADER" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}
trap cleanup EXIT

kubectl -n "$REG_NS" delete pod "$LOADER" --ignore-not-found >/dev/null 2>&1 || true
kubectl -n "$REG_NS" run "$LOADER" --image="$SKOPEO_IMAGE" --restart=Never \
  --overrides='{"spec":{"containers":[{"name":"image-loader","image":"'"$SKOPEO_IMAGE"'","command":["sleep","900"],"resources":{"requests":{"cpu":"50m","memory":"64Mi"},"limits":{"memory":"512Mi"}}}]}}' \
  >/dev/null
kubectl -n "$REG_NS" wait --for=condition=Ready "pod/$LOADER" --timeout=300s >/dev/null

echo "Pushing $original to the lab registry as $APP:$tag and $APP:unsigned"
docker save "$original" | kubectl -n "$REG_NS" exec -i "$LOADER" -- sh -c 'cat >/tmp/app.tar'

loader() {
  kubectl -n "$REG_NS" exec "$LOADER" -- "$@"
}

# Two manifest formats of the same layers give two digests: one image to sign
# and one that stays unsigned, both pullable.
loader skopeo copy --quiet --format v2s2 --dest-tls-verify=false \
  docker-archive:/tmp/app.tar "docker://$IN_CLUSTER/$APP:$tag"
loader skopeo copy --quiet --format oci --dest-tls-verify=false \
  docker-archive:/tmp/app.tar "docker://$IN_CLUSTER/$APP:unsigned"

digest_of() {
  loader skopeo inspect --tls-verify=false --format '{{.Digest}}' "docker://$IN_CLUSTER/$APP:$1" | tr -d '\r'
}
signed="$(digest_of "$tag")"
unsigned="$(digest_of unsigned)"

for d in "$signed" "$unsigned"; do
  if ! printf '%s' "$d" | grep -Eq '^sha256:[0-9a-f]{64}$'; then
    echo "ERROR: the registry answered '$d' for a digest. Check it is serving:" >&2
    echo "         kubectl -n $REG_NS logs deploy/registry --tail=20" >&2
    exit 1
  fi
done
if [ "$signed" = "$unsigned" ]; then
  echo "ERROR: both pushes have digest $signed, so the unsigned copy cannot be told apart." >&2
  exit 1
fi

kubectl -n "$REG_NS" create configmap "$STATE" \
  --from-literal=candidate="$NODE_REF/$APP@$signed" \
  --from-literal=candidate-in-cluster="$IN_CLUSTER/$APP@$signed" \
  --from-literal=unsigned="$NODE_REF/$APP@$unsigned" \
  --from-literal=original="$original" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

echo "The build to sign:   $IN_CLUSTER/$APP@$signed"
echo "Pods pull it as:     $NODE_REF/$APP@$signed"
echo "The unsigned copy:   $NODE_REF/$APP@$unsigned"

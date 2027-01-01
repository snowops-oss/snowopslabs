#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Gives the shop its catalogue, notes which namespace this drill started with,
# and waits for the first orders. What exists already is left alone, so a second
# activation in the middle of a drill does not undo it.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/_recovery.sh"

kubectl -n "$SHOP_NS" rollout status deployment/shop --timeout=180s
kubectl -n "$CUSTOMERS_NS" rollout status deployment/customers --timeout=180s
kubectl -n "$CUSTOMERS_NS" exec deploy/customers -- python3 /code/send_catalogue.py </dev/null

if ! kubectl -n "$CUSTOMERS_NS" get configmap first-shop >/dev/null 2>&1; then
  uid=$(kubectl get namespace "$SHOP_NS" -o jsonpath='{.metadata.uid}')
  kubectl -n "$CUSTOMERS_NS" create configmap first-shop --from-literal=uid="$uid"
fi

waited=0
until [ "$(in_pod "$CUSTOMERS_NS" customers cat /record/orders.log | grep -c .)" -ge 3 ]; do
  [ "$waited" -lt 90 ] || fail "the shop takes no orders." "Look: kubectl -n $CUSTOMERS_NS logs deploy/customers"
  sleep 3
  waited=$((waited + 3))
done
echo "The shop is open, and customers order once a second."

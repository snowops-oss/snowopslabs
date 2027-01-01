#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The recovery time: how long customers had no shop with their orders in it, from
# the last order before it was lost to the first one the restored shop took. They
# have to be able to order now as well.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/../scripts/_recovery.sh"

need_numbers
[ -n "$outage" ] || fail "no customer has placed an order since the restore, so the outage is not over." \
  "Look: kubectl -n $SHOP_NS get pods, and kubectl -n $CUSTOMERS_NS logs deploy/customers --tail=5"
[ "$kept" -gt 0 ] || fail "the shop takes orders again and has none of the $placed it had before, so it is not recovered." \
  "Delete the namespace and restore a backup that holds the volume."
[ "$silence" -le 10 ] || fail "customers are refused right now: their last order is $(spell "$silence") old." \
  "The shop's pod is not all it takes. Look: kubectl -n $SHOP_NS get pods,services,endpointslices"
most=$(target outage)
[ "$outage" -le "$most" ] || fail "customers waited $(spell "$outage"), and the target is $(spell "$most")." \
  "Have the restore command ready before you destroy the shop, and run the drill once more."
echo "OK: recovery time $(spell "$outage"), target $(spell "$most")"

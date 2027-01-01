#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The data is back, byte for byte: the catalogue has the checksum the customers
# wrote down, and every order the shop held when it was backed up is there with
# the receipt its customer got.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/../scripts/_recovery.sh"

need_numbers
again="Delete the namespace and restore a backup that holds the volume: one taken with --default-volumes-to-fs-backup."
[ "$kept" -gt 0 ] || fail "the shop is back and empty: of the $placed orders it had accepted, none is there." \
  "Its objects came back, and its volume is a new one." "$again"
[ "$holes" -eq 0 ] || fail "orders that the shop had when it was backed up are missing: $holes." "$again"

want=$(in_pod "$CUSTOMERS_NS" customers cat /record/catalogue.sha256) || want=
[ -n "$want" ] || fail "the customers have no checksum of the catalogue, so it was not compared." \
  "Stage the drill again: labctl scenario reset disaster-recovery"
got=$(in_pod "$SHOP_NS" shop sha256sum /data/catalogue.bin) || got=
[ -n "$got" ] || fail "the orders are back, and the catalogue is not." "$again"
[ "${got%% *}" = "$want" ] || fail "the catalogue came back with other bytes: its checksum is ${got%% *}, and was $want." "$again"
echo "OK: the catalogue is back with its checksum, and so are $kept of $placed orders, receipt for receipt"

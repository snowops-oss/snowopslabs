#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The recovery point: how far back in time the restored shop is, by the last
# order it kept and the last one its customers placed before it was lost.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/../scripts/_recovery.sh"

need_numbers
[ "$kept" -gt 0 ] || fail "everything is lost: none of the $placed orders is in the restored shop." \
  "Restore a backup that holds the volume, then measure again."
most=$(target loss)
[ "$loss" -le "$most" ] || fail "the last $(spell "$loss") of orders are gone, and the target is $(spell "$most")." \
  "You lose what was written after the last backup. Take a new one, destroy the shop soon after, and restore it."
echo "OK: recovery point $(spell "$loss"), $lost orders lost, target $(spell "$most")"

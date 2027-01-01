#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Prints what the recovery cost: the orders that came back, the recovery point
# and the recovery time. The checks grade the same numbers. Above them it draws
# the drill as its customers saw it.
set -eu
# shellcheck source=./scenarios/disaster-recovery/scripts/_recovery.sh
. "$(dirname "$0")/_recovery.sh"

need_numbers
# One character stands for a slice of the time around the loss. Where a slice
# holds lost orders and kept ones, the lost ones show. A pause too short to leave
# a slice empty still gets one.
awk -v cut="$restored_at" '
  file == 1 { shop[$0] = 1; next }
  {
    at[++n] = $2; kept[n] = (($3 " " $4) in shop)
    if ($1 >= cut) { if (!back) back = $2 } else if (kept[n]) from = $2
  }
  END {
    if (!from) from = at[1]
    to = back ? back : at[n]
    around = int((to - from) / 4) + 5
    from -= around; to += around
    if (from < at[1]) from = at[1]
    if (to > at[n]) to = at[n]
    step = int((to - from) / 60) + 1
    for (i = 1; i <= n; i++) {
      if (at[i] < from || at[i] > to) continue
      slot = int((at[i] - from) / step)
      if (line[slot] == "") line[slot] = "#"
      if (!kept[i]) line[slot] = "x"
      if (i > 1 && at[i - 1] >= from && at[i] - at[i - 1] > 3 && slot - int((at[i - 1] - from) / step) < 2)
        pause[int(((at[i] + at[i - 1]) / 2 - from) / step)] = 1
    }
    for (i in pause) line[i] = "."
    for (i = 0; i <= int((to - from) / step); i++) printf "%s", (line[i] == "") ? "." : line[i]
    printf "\n# kept  x lost  . no order taken  (%d s each)\n\n", step
  }' file=1 "$work/ledger" file=2 "$work/record"
echo "Restored from the backup $backup at $restored_at"
echo "  orders placed before the restore $placed"
echo "  of these in the restored shop    $kept"
echo "  lost                             $lost"
[ "$gone" -eq 0 ] || echo "  lost in an earlier round         $gone"
if [ "$kept" -gt 0 ]; then
  echo "  recovery point (RPO)             $(spell "$loss"), target $(spell "$(target loss)")"
else
  echo "  recovery point (RPO)             none: the volume came back empty"
fi
if [ "$kept" -eq 0 ]; then
  echo "  recovery time (RTO)              still running: the shop is not recovered"
elif [ "$silence" -gt 10 ]; then
  echo "  recovery time (RTO)              still running: no order for $(spell "$silence")"
elif [ -n "$outage" ]; then
  echo "  recovery time (RTO)              $(spell "$outage"), target $(spell "$(target outage)")"
else
  echo "  recovery time (RTO)              still running: no order since the restore"
fi
